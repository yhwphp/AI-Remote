# Shared by build.sh and Installer/build.sh. Keep the private key in the login keychain.
identity_file="$HOME/Library/Application Support/AI Remote/signing-identity"
if [[ -f "$identity_file" ]]; then
  signing_identity=$(cat "$identity_file")
  if ! [[ "$signing_identity" =~ ^[0-9A-Fa-f]{40}$ ]]; then
    echo "签名身份配置无效，已停止。请检查 $identity_file" >&2
    exit 1
  fi
else
  signing_identity=${AI_REMOTE_SIGNING_IDENTITY:--}
fi

verify_remote_signature() {
  local app_path="$1"
  if [[ "$signing_identity" == "-" ]]; then
    codesign --verify --strict --deep --verbose=2 "$app_path"
  else
    codesign --verify --strict --deep --verbose=2 \
      -R "=identifier \"app.airemote.g9n9n.desktop\" and certificate leaf = H\"$signing_identity\"" "$app_path"
  fi
}
