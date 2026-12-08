#!/bin/sh
set -eu

for arch in $ARCHS; do
    sources="$OBJECT_FILE_DIR_normal/$arch/$PRODUCT_MODULE_NAME.SwiftFileList"
    if [ -s "$sources" ]; then
        # SwiftFileList uses backslash-escaped paths. The checker accepts raw paths.
        paths=$(mktemp "$TARGET_TEMP_DIR/avk-sources.XXXXXX")
        trap 'rm -f "$paths"' EXIT
        sed 's/\\\(.\)/\1/g' "$sources" > "$paths"
        set -- --file-list "$paths" --version "$MARKETING_VERSION" --build "$CURRENT_PROJECT_VERSION"
        if [ -n "${APP_AVAILABILITY_SEVERITY:-}" ]; then
            set -- "$@" --severity "$APP_AVAILABILITY_SEVERITY"
        fi
        "$PODS_ROOT/AppVersionKit/Plugins/app-availability-check" "$@"
        exit 0
    fi
done
echo "error: AppVersionKit could not find the Swift source list for $TARGET_NAME" >&2
exit 2
