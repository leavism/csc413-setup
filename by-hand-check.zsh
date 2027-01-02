(
  missing=""
  check() {
    name="$1"; expected="$2"; shift 2
    output="$("$@" 2>&1)"
    if found="$(echo "$output" | grep -i -m 1 -E "$expected")"; then
      echo "  ok       $name: $found"
    else
      echo "  MISSING  $name: $(echo "$output" | head -n 1)"
      case ",$missing," in *",$name,"*) ;; *) missing="${missing:+$missing,}$name" ;; esac
    fi
  }
  github=""
  until [ -n "$github" ]; do printf "GitHub username: "; read -r github || break; done
  check java 'version "(2[5-9]|[3-9][0-9])[."]' java -version
  check java '^javac (2[5-9]|[3-9][0-9])' javac -version
  check git '^git version' git --version
  check gh '^gh version' gh --version
  check sqlite '^3[.]' sqlite3 --version
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ]; then
    check homebrew '^Homebrew [0-9]' brew --version
  fi
  java="$(javac -version 2>/dev/null | sed "s/^javac //; s/[^0-9].*//")"
  if [ -z "$missing" ]; then
    line="CSC413 READY github=$github system=mac-by-hand java=$java"
  else
    line="CSC413 STUCK github=$github system=mac-by-hand missing=$missing"
  fi
  echo
  echo "Your line for Canvas:"
  echo "$line"
  echo
  if printf "%s" "$line" | pbcopy >/dev/null 2>&1; then
    echo "It is copied already. Paste it into Canvas."
  else
    echo "Select the line, copy it, and paste it into Canvas."
  fi
)
