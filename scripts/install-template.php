<?php

// Runs inside the released Forest control-plane image, with only this PR template
// mounted as the catalog. Docker on the runner stands in for the remote agent.
use Dotenv\Dotenv;
use Forest\Deployments\Application\Orchestration\StepPayloads;
use Forest\Deployments\Domain\Models\Deployment;
use Forest\Fleet\Domain\Models\Agent;
use Forest\Projects\Contracts\ProjectDirectory;
use Forest\Projects\Contracts\ServiceKind;
use Forest\Servers\Domain\Models\Server;
use Forest\Sites\Contracts\SiteDirectory;
use Forest\Templates\Application\Catalog\Catalog;
use Illuminate\Contracts\Console\Kernel;
use Illuminate\Contracts\Http\Kernel as HttpKernel;
use Illuminate\Http\Request;

putenv('APP_KEY=base64:'.base64_encode(random_bytes(32)));
require 'vendor/autoload.php';
$app = require 'bootstrap/app.php';
$artisan = $app->make(Kernel::class);
$artisan->bootstrap();

try {
    $slug = $argv[1];
    $template = app(Catalog::class)->find($slug)
        ?? throw new RuntimeException("Forest did not load $slug from the PR catalog. Check min_forest and template.yaml.");

    // Use Forest's own validator and sample values. Leave defaults and generation
    // to the deploy API so it resolves them against the actual site domains.
    if ($artisan->call('templates:render', ['template' => "/catalog/$slug", '--env-file' => '/tmp/sample.env']) !== 0) {
        throw new RuntimeException($artisan->output());
    }
    $samples = Dotenv::parse(file_get_contents('/tmp/sample.env'));
    $inputs = [];
    foreach ($template->inputs as $input) {
        if ($input->required && $input->default === null && $input->generate === null) {
            $inputs[$input->key] = $samples[$input->key];
        }
    }

    foreach (['migrate --force', 'forest:keys:generate-kek', 'forest:admin admin@example.com --token=install-test --json'] as $command) {
        if ($artisan->call($command) !== 0) {
            throw new RuntimeException("Forest setup failed ($command).");
        }
    }
    $admin = json_decode($artisan->output(), true, flags: JSON_THROW_ON_ERROR);
    $org = $admin['organization_id'];
    $projects = app(ProjectDirectory::class);
    $env = $projects->defaultEnvironment($org) ?? throw new RuntimeException('No default environment.');

    // An online app server lets Forest plan a real deployment without enrolling a host.
    $server = Server::create([
        'organization_id' => $org, 'name' => 'runner', 'type' => 'app', 'status' => 'active',
        'provider' => 'custom', 'stack' => [], 'ipv4' => '192.0.2.1', 'timezone' => 'UTC', 'provisioned_at' => now(),
    ]);
    Agent::create([
        'organization_id' => $org, 'server_id' => $server->id, 'status' => 'online',
        'enrolled_at' => now(), 'last_heartbeat_at' => now(),
    ]);

    echo "Installing $slug in the default project ({$env->slug})\n";
    $url = "https://localhost/api/v1/projects/$env->projectId/$env->slug/templates/$slug/deploy";
    $request = Request::create($url, 'POST', [
        'source' => 'catalog', 'server_ids' => [$server->id], 'inputs' => $inputs,
    ], server: ['HTTP_ACCEPT' => 'application/json', 'HTTP_AUTHORIZATION' => 'Bearer '.$admin['token']]);
    $response = app(HttpKernel::class)->handle($request);
    if ($response->getStatusCode() !== 201) {
        throw new RuntimeException("Deploy returned HTTP {$response->getStatusCode()}: ".$response->getContent());
    }
    $result = $response->getData(true);
    $data = $result['data'];
    if (empty($data['deployment_id'])) {
        throw new RuntimeException('No deployment started. '.implode(' ', $result['warnings']));
    }
    $site = app(SiteDirectory::class)->find($data['site_id']);
    $installed = $site->compose?->template;
    if ($projects->projectOf(ServiceKind::Site, $site->id)?->environmentId !== $env->id
        || ($installed['source'] ?? null) !== 'catalog' || $installed['slug'] !== $slug
        || $installed['version'] !== $template->version) {
        throw new RuntimeException('The expected template was not installed in the default environment.');
    }

    // Export the files of the actual activation step, including port mappings
    // and the resolved environment. Never print the token or the generated .env.
    $deployment = Deployment::findOrFail($data['deployment_id']);
    $step = $deployment->steps->firstWhere('command_type', 'docker.compose.up');
    if (!$deployment->status->isActive() || !$step) {
        throw new RuntimeException($deployment->error ?? $deployment->waiting_reason ?? 'Missing Compose activation step.');
    }
    $payload = app(StepPayloads::class)->for($step, $deployment, $site);
    $files = array_column($payload['files'], 'content', 'name');
    foreach (['compose.yaml', '.env'] as $name) {
        file_put_contents("/out/$name", $files[$name]);
    }
    $probes = [];
    foreach ($template->public as $public) {
        $name = $public['service'];
        $service = $site->compose->publicService($name);
        if (!$service?->hostPort || $service->port !== $public['port']
            || $service->healthCheckPath !== ($public['health_check_path'] ?? null) || empty($data['domains'][$name])) {
            throw new RuntimeException("Forest did not publish $name as declared in template.yaml.");
        }
        $probes[] = [
            'service' => $name, 'port' => $service->hostPort,
            'path' => $service->healthCheckPath, 'domain' => $data['domains'][$name],
        ];
    }
    file_put_contents('/out/public.json', json_encode($probes, JSON_THROW_ON_ERROR));
} catch (Throwable $error) {
    error_log($error->getMessage());
    exit(1);
}
