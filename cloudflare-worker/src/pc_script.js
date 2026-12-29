export const PC_PS1_SCRIPT = `# CloudeX PC Cloud Disk Bootstrapper (Windows)
# Delegates to pure Node.js cloudex-cli@latest so login, Google/Email/Phone/Code pairing,
# X:\\ virtual drive mount, 2-way HF dataset sync, and remote phone uninstall work reliably.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$cmdArg = if ($args.Count -gt 0 -and $args[0]) { [string]$args[0] } else { "login" }

if (Get-Command npx.cmd -ErrorAction SilentlyContinue) {
    & npx.cmd --yes cx-pc@latest $cmdArg
    exit $LASTEXITCODE
} elseif (Get-Command npx -ErrorAction SilentlyContinue) {
    & npx --yes cx-pc@latest $cmdArg
    exit $LASTEXITCODE
} else {
    Write-Host "Node.js (npx) is required for CloudeX PC CLI. Install Node.js 18+ from https://nodejs.org and run: npx cx-pc" -ForegroundColor Yellow
    exit 1
}
`;
