#!/bin/bash
#
# CSC 413, Spring 2027: sets up a Mac for the course, then checks it.
#
# It installs only what is missing, so it is safe to run again at any time.
# At the end it prints one line that starts with CSC413. Paste that line into Canvas.
#
# On Linux it installs nothing. It checks what is there and says what is missing.
# On Windows, use setup.ps1 instead.

GH_VERSION="2.108.0"

MISSING=""
SYSTEM=""
GITHUB_NAME=""
JAVA_FOUND=""
CODE=""

say()     { printf '\n%s\n' "$1"; }
ok()      { printf '  ok       %s\n' "$1"; }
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

java_is_ready() {
  JAVA_FOUND="$(java_version)"
  [ -n "$JAVA_FOUND" ] && [ "$JAVA_FOUND" -ge 25 ] 2>/dev/null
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

load_brew() {
  local brew
  for brew in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$brew" ]; then eval "$("$brew" shellenv)"; return 0; fi
  done
  have brew
}

# ---- Your GitHub account ----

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
    status="$(curl -s -m 20 -o /dev/null -w '%{http_code}' "https://api.github.com/users/$answer")"
    if [ "$status" = "404" ]; then
      echo "  GitHub has no account called $answer. Check the spelling, or make the account at https://github.com/signup"
      continue
    fi
    GITHUB_NAME="$answer"
    return
  done
}

# ---- Installing on a Mac ----

install_on_mac() {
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
      return
    fi
  fi
  # New terminals have to find Homebrew too.
  local profile="$HOME/.zprofile"
  case "$SHELL" in */bash) profile="$HOME/.bash_profile" ;; esac
  if [ "$brew_on_path" = no ] && ! grep -qs 'brew shellenv' "$profile"; then
    printf '\neval "$(%s/bin/brew shellenv)"\n' "$(brew --prefix)" >> "$profile"
  fi

  say "Git"
  if git --version >/dev/null 2>&1; then ok "already there"; else brew install git; fi

  say "Java 25"
  if java_is_ready; then
    ok "already there"
  elif link_brew_java; then
    ok "linked"
  else
    echo "  This step may ask for the password of this Mac again."
    if brew list --cask temurin@25 >/dev/null 2>&1; then
      # Homebrew remembers this one, but it does not work. A plain install would skip it.
      brew reinstall --cask temurin@25
    else
      brew install --cask temurin@25
    fi
  fi

  say "VS Code"
  if find_code; then ok "already there"; else brew install --cask visual-studio-code; find_code; fi
  # Installed by hand, VS Code has no command for the terminal. The course uses that command.
  if [ -n "$CODE" ] && ! have code; then
    ln -sf "$CODE" "$(brew --prefix)/bin/code" && hash -r
  fi

  say "The Java extensions for VS Code"
  if has_java_pack; then ok "already there"; elif [ -n "$CODE" ]; then "$CODE" --install-extension vscjava.vscode-java-pack; fi

  say "The GitHub command line tool"
  if have gh; then
    ok "already there"
  else
    install_gh
  fi
}

# Homebrew's own openjdk@25 stays hidden from the terminal until it is linked like this.
link_brew_java() {
  local jdk
  jdk="$(brew --prefix)/opt/openjdk@25/libexec/openjdk.jdk"
  [ -d "$jdk" ] || return 1
  echo "  Homebrew's openjdk@25 is on this Mac, but the terminal cannot find it yet. Linking it."
  echo "  This step may ask for the password of this Mac."
  sudo mkdir -p /Library/Java/JavaVirtualMachines
  sudo ln -sfn "$jdk" /Library/Java/JavaVirtualMachines/openjdk-25.jdk
  hash -r
  java_is_ready
}

# Straight from GitHub, because Homebrew has no finished copy for Intel Macs or for macOS 14 and older.
# On those it would build gh from its source code, which is slow and can fail.
install_gh() {
  local dir name chip="arm64"
  case "$SYSTEM" in mac-intel*) chip="amd64" ;; esac
  name="gh_${GH_VERSION}_macOS_${chip}"
  dir="$(mktemp -d)" || return
  curl -fsSL -o "$dir/gh.zip" "https://github.com/cli/cli/releases/download/v${GH_VERSION}/${name}.zip" &&
    unzip -q "$dir/gh.zip" -d "$dir" &&
    cp "$dir/$name/bin/gh" "$(brew --prefix)/bin/gh"
  rm -rf "$dir"
}

# ---- The check ----

check() {
  hash -r
  say "Checking everything"

  if [ "${SYSTEM#mac}" != "$SYSTEM" ]; then
    if have brew; then ok "Homebrew"; else missing homebrew "Homebrew"; fi
  fi

  if git --version >/dev/null 2>&1; then ok "$(git --version)"; else missing git "Git"; fi

  if java_is_ready; then
    ok "Java $JAVA_FOUND compiles and runs a program"
  elif [ -n "$JAVA_FOUND" ]; then
    missing java "Java: this terminal uses version $JAVA_FOUND, and the course needs 25 or newer"
  elif java_is_installed; then
    missing java "Java: it is there, but it is older than 25 or does not work ($(command -v javac)${JAVA_HOME:+, JAVA_HOME is $JAVA_HOME})"
  else
    missing java "Java 25${JAVA_HOME:+ (JAVA_HOME is $JAVA_HOME)}"
  fi

  if find_code && have code; then ok "VS Code"; else missing vscode "VS Code, or its terminal command code"; fi
  if has_java_pack; then ok "The Java extensions for VS Code"; else missing java-extensions "The Java extensions for VS Code"; fi
  if gh --version >/dev/null 2>&1; then ok "$(gh --version | head -n 1)"; else missing gh "The GitHub command line tool"; fi
  if sqlite3 --version >/dev/null 2>&1; then ok "The SQLite shell"; else missing sqlite "The SQLite shell"; fi
  if [ -n "$GITHUB_NAME" ]; then ok "GitHub account: $GITHUB_NAME"; else missing github-account "A GitHub account"; fi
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
  if have pbcopy && printf '%s' "$line" | pbcopy; then echo "It is copied already. In Canvas, press Cmd+V."; fi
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
      SYSTEM="linux" ;;
    *)
      echo "On Windows, open PowerShell and use the Windows command from the page."
      return 1 ;;
  esac

  echo "CSC 413 setup. It installs only what is missing, and you can run it again at any time."
  ask_github_name
  if [ "$SYSTEM" = "linux" ]; then
    say "On Linux this only checks. Install what is missing with your own package manager."
  else
    install_on_mac
  fi
  check
  report
}

# Kept on the last line, so that nothing runs if the download stops halfway.
main
