{
  description = "Sure mobile app development shell";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forEachSystem =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f (
            import nixpkgs {
              inherit system;
              config = {
                allowUnfree = true;
                android_sdk.accept_license = true;
              };
            }
          )
        );

      # AGP 8.9's default; it installs this one regardless of compileSdk
      buildToolsVersion = "35.0.0";
      # flutter.ndkVersion of Flutter 3.32. Flutter's Gradle plugin adds an empty CMake
      # project so that AGP installs this NDK for stripping the plugins' .so files
      ndkVersion = "26.3.11579264";
      cmakeVersion = "3.22.1";
    in
    {
      devShells = forEachSystem (
        pkgs:
        let
          isArm = pkgs.stdenv.hostPlatform.isAarch64;

          stockSdk =
            (pkgs.androidenv.composeAndroidPackages {
              # The app and its plugins compile against these
              platformVersions = [
                "34"
                "35"
                "36"
              ];
              buildToolsVersions = [ buildToolsVersion ];
              includeNDK = !isArm;
              ndkVersions = [ ndkVersion ];
              includeCmake = !isArm;
              cmakeVersions = [ cmakeVersion ];
            }).androidsdk;
          stockAndroidHome = "${stockSdk}/libexec/android-sdk";

          # Google ships the SDK's native tools for linux-x86_64 only, except an aapt2 on
          # Maven (since AGP 9.5) and a beta NDK built for linux-arm64
          aapt2Version = "9.5.3-16666295";
          aapt2Arm64 = pkgs.stdenvNoCC.mkDerivation {
            pname = "aapt2-linux-arm64";
            version = aapt2Version;
            src = pkgs.fetchurl {
              url = "https://dl.google.com/android/maven2/com/android/tools/build/aapt2/${aapt2Version}/aapt2-${aapt2Version}-linux_arm64.jar";
              hash = "sha256-1w5BxNEDvf9s4mIERyOLfiBC3aWD1duP8P+B6ABYsCg=";
            };
            nativeBuildInputs = [ pkgs.unzip ];
            unpackPhase = "unzip $src";
            installPhase = ''
              mkdir -p $out/bin
              cp -r aapt2 lib64 $out/bin/
              chmod +x $out/bin/aapt2
            '';
            # Bundles its own musl and libc++ next to the binary
            dontFixup = true;
          };

          # The NDK's jemalloc is built for 4K pages and aborts on 16K-page kernels
          # (Asahi). The tools need none of its extensions, so an empty library lets
          # them fall back to musl's malloc.
          jemallocStub = pkgs.runCommandCC "libjemalloc5-stub" { } ''
            mkdir $out
            : > empty.c
            $CC -shared -nostdlib -Wl,-soname,libjemalloc5.so -o $out/libjemalloc5.so empty.c
          '';

          ndkArm64 = pkgs.stdenvNoCC.mkDerivation {
            pname = "android-ndk-linux-arm64";
            version = "r31-beta1";
            src = pkgs.fetchurl {
              url = "https://dl.google.com/android/repository/android-ndk-r31-beta1-linux-arm64.zip";
              hash = "sha256-XxGvTeirmH0vY65IXDvB/A+Q3/zEFxb+DvcKb1gYR/k=";
            };
            nativeBuildInputs = [ pkgs.unzip ];
            installPhase = ''
              cp -r . $out
              prebuilt=$out/toolchains/llvm/prebuilt
              cp ${jemallocStub}/libjemalloc5.so $prebuilt/linux-arm64/lib/libjemalloc5.so
              # AGP looks for the toolchain under the x86_64 host tag on every Linux host
              ln -s linux-arm64 $prebuilt/linux-x86_64
              # AGP only accepts the NDK revision Flutter pins; r31 is a newer drop-in
              printf 'Pkg.Desc = Android NDK\nPkg.Revision = ${ndkVersion}\n' > $out/source.properties
            '';
            # Bundles its own musl and libc++ next to each binary
            dontFixup = true;
          };

          armAndroidHome = pkgs.runCommand "android-sdk-arm64" { } ''
            cp -rsL ${stockAndroidHome} $out
            chmod -R u+w $out

            rm $out/platform-tools/adb $out/platform-tools/fastboot
            ln -s ${pkgs.android-tools}/bin/adb ${pkgs.android-tools}/bin/fastboot $out/platform-tools/

            rm $out/build-tools/${buildToolsVersion}/aapt2
            ln -s ${aapt2Arm64}/bin/aapt2 $out/build-tools/${buildToolsVersion}/aapt2

            mkdir -p $out/ndk
            ln -s ${ndkArm64} $out/ndk/${ndkVersion}

            cmakeDir=$out/cmake/${cmakeVersion}
            mkdir -p $cmakeDir/bin
            ln -s ${pkgs.cmake}/bin/cmake ${pkgs.ninja}/bin/ninja $cmakeDir/bin/
            printf 'Pkg.Desc = CMake\nPkg.Revision = ${cmakeVersion}\n' > $cmakeDir/source.properties
          '';

          androidHome = if isArm then armAndroidHome else stockAndroidHome;
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.flutter332
              pkgs.jdk17
            ]
            ++ pkgs.lib.optional isArm pkgs.android-tools;

            ANDROID_HOME = androidHome;
            ANDROID_SDK_ROOT = androidHome;
            JAVA_HOME = pkgs.jdk17.home;
            # nixpkgs' flutter passes this to Gradle as android.aapt2FromMavenOverride
            NIX_AAPT2_BINARY_PATH = "${androidHome}/build-tools/${buildToolsVersion}/aapt2";
          };
        }
      );
    };
}
