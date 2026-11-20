# EXAMPLE free pack engine. The real free pack (44 tweaks, installers, health checks) is served only to
# signed-in Discord users by /api/free/pack and is not part of this repository.
function Get-FreeTweaks {
    @(
        @{ Id = 'example-free-one'; Cat = 'Gaming'; Name = 'Example free tweak'; Level = 'Safe' }
        @{ Id = 'example-free-two'; Cat = 'Privacy'; Name = 'Another example'; Level = 'Safe' }
    )
}

function Get-InstallItems { @() }
function Install-TimerService { $false }
function Get-TimerLine { '' }
function Get-SystemReport { @() }
