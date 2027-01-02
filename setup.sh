#!/bin/bash
#
# CSC 413, Spring 2027: sets up a Mac or an Ubuntu computer for the course, then checks it.
#
# It installs only what is missing, so it is safe to run again at any time.
# At the end it prints one line that starts with CSC413. Paste that line into Canvas.
#
# It installs on Ubuntu too. On any other Linux it only checks and says what is missing.
# On Windows, use setup.ps1 instead.

GH_VERSION="2.108.0"

MISSING=""
SYSTEM=""
GITHUB_NAME=""
JAVA_FOUND=""
CODE=""
WANT_CODE=yes
PROFILE=""
MAC_JAVAS="/Library/Java/JavaVirtualMachines"

say()     { printf '\n%s\n' "$1"; }
ok()      { printf '  ok       %s\n' "$1"; }
note()    { printf '  note     %s\n' "$1"; }
missing() { printf '  MISSING  %s\n' "$2"; MISSING="${MISSING:+$MISSING,}$1"; }
have()    { command -v "$1" >/dev/null 2>&1; }

# ---- What is on this computer ----

# Compiles and runs a tiny program, and prints the Java version it ran on.
# Prints nothing when java or javac is missing, broken, or very old.
java_version() {
  local dir
  dir="$(mktemp -d)" || return
  echo 'public class SetupCheck { public static void main(String[] args) { System.out.println(Runtime.version().feature()); } }' > "$dir/SetupCheck.java"
  (cd "$dir" && javac SetupCheck.java && java SetupCheck) 2>/dev/null
  rm -rf "$dir"
}

# The course needs Java 25 or newer. When that is missing, this installs Java 25, the long-term version.
java_is_ready() {
  JAVA_FOUND="$(java_version)"
  [ "${JAVA_FOUND:-0}" -ge 25 ] 2>/dev/null
}

# Every Mac has a file called javac, also when Java is not installed, so ask macOS itself.
java_is_installed() {
  if [ -x /usr/libexec/java_home ]; then /usr/libexec/java_home >/dev/null 2>&1; else have javac; fi
}

# Finds VS Code's command, also when VS Code was installed by hand.
find_code() {
  local app
  CODE=""
  if have code; then CODE="code"; return 0; fi
  for app in "/Applications/Visual Studio Code.app" "$HOME/Applications/Visual Studio Code.app"; do
    if [ -x "$app/Contents/Resources/app/bin/code" ]; then
      CODE="$app/Contents/Resources/app/bin/code"
      return 0
    fi
  done
  return 1
}

has_java_pack() {
  [ -n "$CODE" ] && "$CODE" --list-extensions 2>/dev/null | grep -qi '^vscjava\.vscode-java-pack$'
}

# The class uses VS Code, but any editor is fine, so nobody has to install it.
ask_about_code() {
  local answer
  if find_code; then return; fi
  say "Do you want VS Code? It is the editor we use in class."
  echo "  You don't need it if you already have another editor that you like for Java."
  printf '  Press Enter to install it, or type n and press Enter to skip it: '
  IFS= read -r answer
  case "$answer" in [Nn]*) WANT_CODE=no ;; esac
}

load_brew() {
  local brew
  for brew in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$brew" ]; then eval "$("$brew" shellenv)"; return 0; fi
  done
  have brew
}

# ---- Your GitHub account ----

# Ubuntu comes with wget and without curl.
web_status() {
  if have curl; then
    curl -s -m 20 -o /dev/null -w '%{http_code}' "$1"
  else
    wget -S -T 20 -t 1 -O /dev/null "$1" 2>&1 | awk '$1 ~ /^HTTP/ { code = $2 } END { print code }'
  fi
}

ask_github_name() {
  local answer status tries=0
  say "What is your GitHub username? It is the name in github.com/NAME, not your email address."
  while [ $tries -lt 5 ]; do
    tries=$((tries + 1))
    printf '  GitHub username: '
    IFS= read -r answer || break
    answer="$(printf '%s' "$answer" | tr -d '[:space:]')"
    answer="${answer#https://}"; answer="${answer#github.com/}"; answer="${answer#@}"; answer="${answer%/}"
    if ! printf '%s' "$answer" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9-]{0,38}$'; then
      echo "  That does not look like a username. It has only letters, digits and hyphens."
      continue
    fi
    status="$(web_status "https://api.github.com/users/$answer")"
    if [ "$status" = "404" ]; then
      echo "  GitHub has no account called $answer. Check the spelling, or make the account at https://github.com/signup"
      continue
    fi
    GITHUB_NAME="$answer"
    return
  done
}

# ---- Installing on a Mac ----

# Homebrew no longer installs on Intel Macs. Those get every tool straight from its maker.
uses_brew() { case "$SYSTEM" in mac-intel*) return 1 ;; esac; }

install_on_mac() {
  # New terminals read this file.
  PROFILE="$HOME/.zprofile"
  case "$SHELL" in */bash) PROFILE="$HOME/.bash_profile" ;; esac

  if uses_brew; then
    install_homebrew || return
  else
    echo
    echo "It asks for the password of this Mac. Nothing appears while you type it. That is normal."
  fi

  say "Git"
  if has_git; then ok "already there"; elif uses_brew; then brew install git; else install_apple_tools; fi

  say "Java 25 or newer"
  if java_is_ready; then
    ok "already there"
  elif link_brew_java; then
    ok "linked"
  elif use_java_25; then
    ok "already there, and now the terminal uses it"
  else
    echo "  This step may ask for the password of this Mac again."
    if ! uses_brew; then
      install_java_package
    elif brew list --cask temurin@25 >/dev/null 2>&1; then
      # Homebrew remembers this one, but it does not work. A plain install would skip it.
      brew reinstall --cask temurin@25
    else
      brew install --cask temurin@25
    fi
    hash -r
    java_is_ready || use_java_25
  fi

  say "VS Code"
  if find_code; then
    ok "already there"
  elif [ "$WANT_CODE" = no ]; then
    ok "skipped, as you chose"
  else
    if uses_brew; then brew install --cask visual-studio-code; else install_code_app; fi
    find_code
  fi
  # Installed by hand, VS Code has no command for the terminal. Git opens VS Code with that command.
  if [ -n "$CODE" ] && ! have code; then
    put_in_bin ln -sf "$CODE" code
  fi

  if [ -n "$CODE" ]; then
    say "The Java extensions for VS Code"
    if has_java_pack; then ok "already there"; else "$CODE" --install-extension vscjava.vscode-java-pack; fi
  fi

  say "The GitHub command line tool"
  if have gh; then
    ok "already there"
  else
    install_gh
  fi
}

install_homebrew() {
  export HOMEBREW_NO_ASK=1 HOMEBREW_NO_ENV_HINTS=1

  local brew_on_path=no
  if have brew; then brew_on_path=yes; fi
  say "Homebrew, the program that installs the others"
  if load_brew; then
    ok "already there"
  else
    echo "  Installing it. It asks for the password of this Mac, and for the RETURN key."
    echo "  Nothing appears while you type the password. That is normal."
    echo "  This is the longest step. It can stay quiet for several minutes."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    if ! load_brew; then
      echo "  Homebrew did not install, so nothing else can be installed either."
      return 1
    fi
  fi
  # New terminals have to find Homebrew too.
  if [ "$brew_on_path" = no ] && ! grep -qs 'brew shellenv' "$PROFILE"; then
    printf '\neval "$(%s/bin/brew shellenv)"\n' "$(brew --prefix)" >> "$PROFILE"
  fi
  return 0
}

# Puts a command where every terminal finds it: put_in_bin cp FILE NAME, or put_in_bin ln -sf FILE NAME
put_in_bin() {
  local name="${*: -1}"
  set -- "${@:1:$#-1}"
  if uses_brew; then
    "$@" "$(brew --prefix)/bin/$name"
  else
    sudo mkdir -p /usr/local/bin && sudo "$@" "/usr/local/bin/$name"
  fi
  hash -r
}

# Every Mac has a file called git. Without Apple's tools, it only opens a window that offers them.
has_git() {
  if [ -x /usr/bin/xcode-select ] && [ "$(command -v git)" = /usr/bin/git ]; then
    xcode-select -p >/dev/null 2>&1 || return 1
  fi
  git --version >/dev/null 2>&1
}

# Git comes with Apple's Command Line Tools. Apple's updater only lists them while this file exists.
install_apple_tools() {
  local flag="/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress" name
  echo "  Installing Apple's Command Line Tools, which Git is part of. It can stay quiet for several minutes."
  touch "$flag"
  name="$(softwareupdate -l 2>/dev/null | sed -n 's/^.*Label: \(Command Line Tools.*\)$/\1/p' | sort | tail -n 1)"
  if [ -n "$name" ]; then sudo softwareupdate -i "$name"; fi
  rm -f "$flag"
  hash -r
  if ! has_git; then
    xcode-select --install
    echo "  A window asks whether to install the command line developer tools. Click Install."
    echo "  When that is finished, run the same command again."
  fi
}

# Temurin's own installer, the same one that Homebrew uses.
install_java_package() {
  local dir
  dir="$(mktemp -d)" || return
  curl -fsSL --retry 3 -o "$dir/java.pkg" \
    https://api.adoptium.net/v3/installer/latest/25/ga/mac/x64/jdk/hotspot/normal/eclipse &&
    sudo installer -pkg "$dir/java.pkg" -target /
  rm -rf "$dir"
}

install_code_app() {
  local dir
  dir="$(mktemp -d)" || return
  echo "  This is a big download, so it can stay quiet for a few minutes."
  curl -fsSL --retry 3 -o "$dir/code.zip" https://update.code.visualstudio.com/latest/darwin/stable &&
    ditto -xk "$dir/code.zip" "$dir" &&
    mv "$dir/Visual Studio Code.app" /Applications/
  rm -rf "$dir"
}

# Homebrew's own openjdk@25 stays hidden from the terminal until it is linked like this.
link_brew_java() {
  local jdk
  have brew || return 1
  jdk="$(brew --prefix)/opt/openjdk@25/libexec/openjdk.jdk"
  [ -d "$jdk" ] || return 1
  echo "  Homebrew's openjdk@25 is on this Mac, but the terminal cannot find it yet. Linking it."
  echo "  This step may ask for the password of this Mac."
  sudo mkdir -p "$MAC_JAVAS"
  sudo ln -sfn "$jdk" "$MAC_JAVAS/openjdk-25.jdk"
  hash -r
  java_is_ready
}

# When JAVA_HOME points to an older Java, the terminal keeps using that one. This makes it use
# Java 25 instead, now and in new windows. The other versions stay installed.
use_java_25() {
  local home old_home="${JAVA_HOME:-}" old_path="$PATH" file="$HOME/.zshrc"
  # A student's own JAVA_HOME is usually in .zshrc, which is read last, so this has to go below it.
  case "$SHELL" in */bash) file="$PROFILE" ;; esac
  for home in "$MAC_JAVAS"/*25*.jdk/Contents/Home; do
    [ -x "$home/bin/javac" ] || continue
    export JAVA_HOME="$home" PATH="$home/bin:$old_path"
    hash -r
    if java_is_ready; then
      if ! grep -qsF "$home" "$file"; then
        { printf '\n# CSC 413 uses Java 25\nexport JAVA_HOME="%s"\nexport PATH="$JAVA_HOME/bin:$PATH"\n' "$home" >> "$file"; } 2>/dev/null ||
          echo "  Could not change $file, so a new window may use the other Java again."
      fi
      return 0
    fi
  done
  if [ -n "$old_home" ]; then JAVA_HOME="$old_home"; else unset JAVA_HOME; fi
  PATH="$old_path"
  hash -r
  return 1
}

# Straight from GitHub, because Homebrew has no finished copy for macOS 14 and older.
# On those it would build gh from its source code, which is slow and can fail.
install_gh() {
  local dir name chip="arm64"
  case "$SYSTEM" in mac-intel*) chip="amd64" ;; esac
  name="gh_${GH_VERSION}_macOS_${chip}"
  dir="$(mktemp -d)" || return
  curl -fsSL -o "$dir/gh.zip" "https://github.com/cli/cli/releases/download/v${GH_VERSION}/${name}.zip" &&
    unzip -q "$dir/gh.zip" -d "$dir" &&
    put_in_bin cp "$dir/$name/bin/gh" gh
  rm -rf "$dir"
}

# ---- Installing on Ubuntu ----

# Prints one value from the file that says which Linux this is.
linux_info() {
  # shellcheck source=/dev/null
  ( . /etc/os-release 2>/dev/null; eval "printf '%s' \"\${$1:-}\"" )
}

# The timeout waits for Ubuntu's own updates, which lock the installer while they run.
apt_update() { sudo apt-get -q -o DPkg::Lock::Timeout=300 update; }
apt_install() {
  sudo env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a \
    apt-get -q -y -o DPkg::Lock::Timeout=300 install "$@"
}

install_on_ubuntu() {
  local tool package packages=""
  echo
  echo "It asks for the password that you log in to this computer with."
  echo "Nothing appears while you type it. That is normal."

  say "Git, the SQLite shell and three small helper tools"
  for tool in git:git sqlite3:sqlite3 curl:curl gpg:gnupg xclip:xclip; do
    package="${tool#*:}"
    if ! have "${tool%%:*}"; then packages="$packages $package"; fi
  done
  if [ -z "$packages" ]; then
    ok "already there"
  else
    apt_update
    # shellcheck disable=SC2086
    apt_install $packages
  fi

  say "Java 25 or newer"
  if java_is_ready; then ok "already there"; else install_ubuntu_java; fi

  say "VS Code"
  if find_code; then
    ok "already there"
  elif [ "$WANT_CODE" = no ]; then
    ok "skipped, as you chose"
  else
    install_ubuntu_code
    find_code
  fi

  if [ -n "$CODE" ]; then
    say "The Java extensions for VS Code"
    if has_java_pack; then ok "already there"; else "$CODE" --install-extension vscjava.vscode-java-pack; fi
  fi

  say "The GitHub command line tool"
  if have gh; then ok "already there"; else install_ubuntu_gh; fi
}

has_java_25_files() { ls -d /usr/lib/jvm/*25*/bin/javac >/dev/null 2>&1; }

# Temurin has its own package source. When it has nothing for this version of Ubuntu,
# or cannot be reached, Ubuntu's own copy of Java 25 does the same job.
install_ubuntu_java() {
  local site="https://packages.adoptium.net/artifactory" name key tool
  name="$(linux_info UBUNTU_CODENAME)"
  key="$(mktemp)" || return
  if ! has_java_25_files &&
    curl -fsL --retry 3 --retry-all-errors -m 30 -o /dev/null "$site/deb/dists/$name/Release" &&
    curl -fsL --retry 3 --retry-all-errors -m 30 -o "$key" "$site/api/gpg/key/public"; then
    sudo install -m 644 "$key" /usr/share/keyrings/adoptium.asc
    echo "deb [signed-by=/usr/share/keyrings/adoptium.asc] $site/deb $name main" |
      sudo tee /etc/apt/sources.list.d/adoptium.list >/dev/null
    apt_update
    apt_install temurin-25-jdk
  fi
  rm -f "$key"
  hash -r
  if ! has_java_25_files; then
    echo "  Temurin is not available here, so this uses Ubuntu's own copy of Java 25."
    apt_update
    apt_install openjdk-25-jdk
  fi
  hash -r
  if java_is_ready; then return; fi
  # This computer uses an older version of Java. Pick 25. The other one stays installed.
  for tool in java javac; do
    name="$(ls -d /usr/lib/jvm/*25*/bin/$tool 2>/dev/null | head -n 1)"
    if [ -n "$name" ]; then sudo update-alternatives --set "$tool" "$name"; fi
  done
}

# These are Microsoft's own steps for Ubuntu. VS Code updates itself through them.
install_ubuntu_code() {
  local key
  key="$(mktemp)" || return
  if curl -fsL --retry 3 --retry-all-errors -m 30 https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor > "$key" && [ -s "$key" ]; then
    sudo install -m 644 "$key" /usr/share/keyrings/microsoft.gpg
    printf '%s\n' "Types: deb" "URIs: https://packages.microsoft.com/repos/code" "Suites: stable" \
      "Components: main" "Architectures: amd64,arm64,armhf" "Signed-By: /usr/share/keyrings/microsoft.gpg" |
      sudo tee /etc/apt/sources.list.d/vscode.sources >/dev/null
    apt_update
    apt_install code
  fi
  rm -f "$key"
}

# Straight from GitHub, because Ubuntu's own copy is much older.
install_ubuntu_gh() {
  local dir name
  name="gh_${GH_VERSION}_linux_$(dpkg --print-architecture).deb"
  dir="$(mktemp -d)" || return
  chmod 755 "$dir"
  curl -fsSL --retry 3 --retry-all-errors -o "$dir/$name" "https://github.com/cli/cli/releases/download/v${GH_VERSION}/${name}" &&
    apt_install "$dir/$name"
  rm -rf "$dir"
}

# ---- The check ----

check() {
  hash -r
  say "Checking everything"

  if [ "${SYSTEM#mac}" != "$SYSTEM" ] && uses_brew; then
    if have brew; then ok "Homebrew"; else missing homebrew "Homebrew"; fi
  fi

  if has_git; then ok "$(git --version)"; else missing git "Git"; fi

  if java_is_ready; then
    ok "Java $JAVA_FOUND compiles and runs a program"
  elif [ -n "$JAVA_FOUND" ]; then
    missing java "Java: this terminal uses version $JAVA_FOUND, and the course needs Java 25 or newer"
  elif java_is_installed; then
    missing java "Java: it is there, but it is very old or does not work ($(command -v javac)${JAVA_HOME:+, JAVA_HOME is $JAVA_HOME})"
  else
    missing java "Java 25 or newer${JAVA_HOME:+ (JAVA_HOME is $JAVA_HOME)}"
  fi

  if gh --version >/dev/null 2>&1; then ok "$(gh --version | head -n 1)"; else missing gh "The GitHub command line tool"; fi
  if sqlite3 --version >/dev/null 2>&1; then ok "The SQLite shell"; else missing sqlite "The SQLite shell"; fi
  if [ -n "$GITHUB_NAME" ]; then ok "GitHub account: $GITHUB_NAME"; else missing github-account "A GitHub account"; fi
  check_code
}

# VS Code is not required, so a problem with it is only a note and never makes a computer STUCK.
check_code() {
  if ! find_code; then
    if [ "$WANT_CODE" = no ]; then
      note "No VS Code, so bring another editor to class"
    else
      note "VS Code is not here. Get it from https://code.visualstudio.com, or use another editor"
    fi
    return
  fi
  if have code; then ok "VS Code"; else note "VS Code is here, but the terminal cannot find its command, code. We fix that in class"; fi
  if has_java_pack; then
    ok "The Java extensions for VS Code"
  else
    note "VS Code has no Java extensions yet. In VS Code, install \"Extension Pack for Java\""
  fi
}

report() {
  local line
  if [ -z "$MISSING" ]; then
    line="CSC413 READY github=$GITHUB_NAME system=$SYSTEM java=$JAVA_FOUND"
    say "This computer is ready for the course."
  else
    line="CSC413 STUCK github=${GITHUB_NAME:-none} system=$SYSTEM missing=$MISSING"
    say "Something is still missing. Run the same command once more, because a second try often fixes it."
    echo "If this line stays the same, submit it anyway, so that I know what to help you with."
  fi
  echo
  echo "Paste this line into Canvas:"
  echo
  echo "    $line"
  echo
  if have pbcopy && printf '%s' "$line" | pbcopy; then
    echo "It is copied already. In Canvas, press Cmd+V."
  elif have xclip && printf '%s' "$line" | xclip -selection clipboard >/dev/null 2>&1; then
    echo "It is copied already. In Canvas, press Ctrl+V."
  elif [ "${SYSTEM#mac}" = "$SYSTEM" ]; then
    echo "Select the line with the mouse and press Ctrl+Shift+C. In Canvas, press Ctrl+V."
  fi
}

main() {
  case "$(uname -s)" in
    Darwin)
      SYSTEM="mac-arm"
      # A terminal that runs under Rosetta says x86_64 on an Apple chip, so ask the chip itself.
      if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" != "1" ]; then SYSTEM="mac-intel"; fi
      SYSTEM="$SYSTEM-$(sw_vers -productVersion | cut -d. -f1)" ;;
    Linux)
      if grep -qi microsoft /proc/version 2>/dev/null; then
        echo "This is Linux inside Windows. The course uses Windows itself, so open PowerShell and use the Windows command."
        return 1
      fi
      SYSTEM="linux"
      case " $(linux_info ID) $(linux_info ID_LIKE) " in
        *" ubuntu "*)
          if [ "$(id -u)" = 0 ]; then
            echo "Run this as yourself, without sudo. It asks for your password when it needs it."
            return 1
          fi
          SYSTEM="$(linux_info ID)-$(linux_info VERSION_ID | cut -d. -f1)" ;;
      esac ;;
    *)
      echo "On Windows, open PowerShell and use the Windows command from the page."
      return 1 ;;
  esac

  echo "CSC 413 setup. It installs only what is missing, and you can run it again at any time."
  ask_github_name
  if [ "$SYSTEM" != linux ]; then ask_about_code; fi
  case "$SYSTEM" in
    mac*) install_on_mac ;;
    linux) say "On this Linux it only checks. Install what is missing with your own package manager." ;;
    *) install_on_ubuntu ;;
  esac
  check
  report
}

# Kept on the last line, so that nothing runs if the download stops halfway.
main
