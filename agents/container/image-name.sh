image_name() {
    local digest
    digest=$(shasum -a 256 < "$1/image/Dockerfile") || return 1
    printf 'local/coding-agents:%s-%s-%s\n' "$(id -u)" "$(id -g)" "${digest:0:16}"
}
