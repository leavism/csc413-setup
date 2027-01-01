# CSC 413, Spring 2027: sets up a Windows computer for the course, then checks it.
#
# It installs only what is missing, so it is safe to run again at any time.
# At the end it prints one line that starts with CSC413. Paste that line into Canvas.
#
# On a Mac, use setup.sh instead.

& {
    $ErrorActionPreference = 'Continue'
    $ProgressPreference = 'SilentlyContinue'
    $state = @{ Missing = @(); GitHub = ''; Java = 0; WantCode = $true }

    function Say($text) { Write-Host ''; Write-Host $text }
    function Ok($text) { Write-Host "  ok       $text" }
    function Note($text) { Write-Host "  note     $text" }
    function Missing($name, $text) { Write-Host "  MISSING  $text"; $state.Missing += $name }
    function Have($name) { [bool](Get-Command $name -CommandType Application -ErrorAction SilentlyContinue) }

    # A terminal only knows the programs that were there when it was opened. This reads the list again.
    function Update-Path {
        $separator = [IO.Path]::PathSeparator
        $parts = @(
            [Environment]::GetEnvironmentVariable('Path', 'Machine')
            [Environment]::GetEnvironmentVariable('Path', 'User')
            $env:PATH
        ) | Where-Object { $_ }
        $seen = @{}
        $env:PATH = (($parts -join $separator) -split [regex]::Escape($separator) |
            Where-Object { $_ -and -not $seen.ContainsKey($_) } |
            ForEach-Object { $seen[$_] = $true; $_ }) -join $separator
    }

    # Compiles and runs a tiny program, and returns the Java version it ran on.
    # Returns 0 when java or javac is missing, broken, or very old.
    function Get-JavaVersion {
        if (-not ((Have 'java') -and (Have 'javac'))) { return 0 }
        $dir = Join-Path ([IO.Path]::GetTempPath()) ('csc413-' + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        $version = 0
        try {
            $source = Join-Path $dir 'SetupCheck.java'
            $program = 'public class SetupCheck { public static void main(String[] args) { System.out.println(Runtime.version().feature()); } }'
            [IO.File]::WriteAllText($source, $program)
            javac -d $dir $source 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0) {
                $printed = java -cp $dir SetupCheck 2>$null | Select-Object -First 1
                if ($printed -match '^\d+$') { $version = [int]$printed }
            }
        } finally {
            Remove-Item -Recurse -Force $dir -ErrorAction SilentlyContinue
        }
        return $version
    }

    function Test-JavaPack {
        if (-not (Have 'code')) { return $false }
        return @(code --list-extensions 2>$null) -contains 'vscjava.vscode-java-pack'
    }

    function Install($id) {
        winget install --exact --id $id --source winget --accept-package-agreements --accept-source-agreements | Out-Host
        Update-Path
    }

    function Read-GitHubName {
        Say 'What is your GitHub username? It is the name in github.com/NAME, not your email address.'
        for ($try = 0; $try -lt 5; $try++) {
            $answer = (Read-Host '  GitHub username') -replace '\s', '' -replace '^https://', '' -replace '^github\.com/', '' -replace '^@', '' -replace '/$', ''
            if ($answer -notmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,38}$') {
                Write-Host '  That does not look like a username. It has only letters, digits and hyphens.'
                continue
            }
            try {
                Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -Uri "https://api.github.com/users/$answer" | Out-Null
            } catch {
                if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) {
                    Write-Host "  GitHub has no account called $answer. Check the spelling, or make the account at https://github.com/signup"
                    continue
                }
            }
            $state.GitHub = $answer
            return
        }
    }

    # The class uses VS Code, but any editor is fine, so nobody has to install it.
    function Read-CodeChoice {
        if (Have 'code') { return }
        Say 'Do you want VS Code? It is the editor we use in class.'
        Write-Host "  You don't need it if you already have another editor that you like for Java."
        $answer = Read-Host '  Press Enter to install it, or type n and press Enter to skip it'
        if ($answer -match '^\s*n') { $state.WantCode = $false }
    }

    function Install-Missing {
        if (-not (Have 'winget')) {
            Say 'This computer does not have winget, the program that installs the others.'
            Write-Host '  Open the Microsoft Store, search for "App Installer", and install or update it.'
            Write-Host '  Then open a new PowerShell window and run the same command again.'
            return
        }
        Write-Host ''
        Write-Host 'Windows may ask several times whether an app may make changes. Click Yes each time.'
        Write-Host 'That window can open behind the others. If nothing moves, look for it in the taskbar.'

        Say 'Git'
        if (Have 'git') { Ok 'already there' } else { Install 'Git.Git' }

        Say 'Java 25 or newer'
        if ((Get-JavaVersion) -ge 25) { Ok 'already there' } else { Install 'EclipseAdoptium.Temurin.25.JDK' }

        Say 'VS Code'
        if (Have 'code') {
            Ok 'already there'
        } elseif (-not $state.WantCode) {
            Ok 'skipped, as you chose'
        } else {
            Install 'Microsoft.VisualStudioCode'
        }

        if (Have 'code') {
            Say 'The Java extensions for VS Code'
            if (Test-JavaPack) { Ok 'already there' } else { code --install-extension vscjava.vscode-java-pack | Out-Host }
        }

        Say 'The GitHub command line tool'
        if (Have 'gh') { Ok 'already there' } else { Install 'GitHub.cli' }

        Say 'The SQLite shell'
        if (Have 'sqlite3') { Ok 'already there' } else { Install 'SQLite.SQLite' }
    }

    function Test-Everything {
        Say 'Checking everything'
        if (Have 'winget') { Ok 'winget' } else { Missing 'winget' 'winget' }
        if (Have 'git') { Ok "$(git --version)" } else { Missing 'git' 'Git' }

        $state.Java = Get-JavaVersion
        # The course needs Java 25 or newer. When that is missing, this installs Java 25, the long-term version.
        if ($state.Java -ge 25) {
            Ok "Java $($state.Java) compiles and runs a program"
        } elseif (Have 'javac') {
            $where = (Get-Command javac -CommandType Application | Select-Object -First 1).Source
            if ($state.Java -gt 0) {
                Missing 'java' "Java: this terminal uses version $($state.Java), and the course needs Java 25 or newer ($where)"
            } else {
                Missing 'java' "Java: it is there, but it is very old or does not work ($where)"
            }
        } else {
            Missing 'java' 'Java 25 or newer'
        }

        if (Have 'gh') { Ok "$(gh --version | Select-Object -First 1)" } else { Missing 'gh' 'The GitHub command line tool' }
        if (Have 'sqlite3') { Ok 'The SQLite shell' } else { Missing 'sqlite' 'The SQLite shell' }
        if ($state.GitHub) { Ok "GitHub account: $($state.GitHub)" } else { Missing 'github-account' 'A GitHub account' }
        Test-Code
    }

    # VS Code is not required, so a problem with it is only a note and never makes a computer STUCK.
    function Test-Code {
        if (Have 'code') {
            Ok 'VS Code'
            if (Test-JavaPack) {
                Ok 'The Java extensions for VS Code'
            } else {
                Note 'VS Code has no Java extensions yet. In VS Code, install "Extension Pack for Java"'
            }
        } elseif ($state.WantCode) {
            Note 'The terminal cannot find VS Code. Get it from https://code.visualstudio.com, or use another editor'
        } else {
            Note 'No VS Code, so bring another editor to class'
        }
    }

    function Write-Report {
        $system = 'windows'
        if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { $system = 'windows-arm' }
        if ($state.Missing.Count -eq 0) {
            $line = "CSC413 READY github=$($state.GitHub) system=$system java=$($state.Java)"
            Say 'This computer is ready for the course.'
        } else {
            $name = 'none'
            if ($state.GitHub) { $name = $state.GitHub }
            $line = "CSC413 STUCK github=$name system=$system missing=$($state.Missing -join ',')"
            Say 'Something is still missing. Open a new PowerShell window and run the same command once more, because a second try often fixes it.'
            Write-Host 'If this line stays the same, submit it anyway, so that I know what to help you with.'
        }
        Write-Host ''
        Write-Host 'Paste this line into Canvas:'
        Write-Host ''
        Write-Host "    $line"
        Write-Host ''
        try {
            Set-Clipboard -Value $line -ErrorAction Stop
            Write-Host 'It is copied already. In Canvas, press Ctrl+V.'
        } catch { }
    }

    Write-Host 'CSC 413 setup. It installs only what is missing, and you can run it again at any time.'
    Read-GitHubName
    Update-Path
    Read-CodeChoice
    Install-Missing
    Update-Path
    Test-Everything
    Write-Report
}
