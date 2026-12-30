set -eu
cd WG28
go test -v .
export CGO_ENABLED=1 GOOS=ios GOARCH=arm64
export CC="$(xcrun -sdk iphoneos -find clang)"
export CGO_CFLAGS="-isysroot $(xcrun -sdk iphoneos --show-sdk-path) -arch arm64 -miphoneos-version-min=17.0"
export CGO_LDFLAGS="$CGO_CFLAGS"
mkdir -p ../.build
go build -buildmode=c-archive -trimpath -o ../.build/libwg28.a .
