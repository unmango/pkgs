{ go_1_26, fetchurl }:

go_1_26.overrideAttrs rec {
  version = "1.26.12";
  src = fetchurl {
    url = "https://go.dev/dl/go${version}.src.tar.gz";
    hash = "sha256-e6hJwtfQxIXHm+RGcKNpMQbmwWrbNz2NUPkvW9EAPAE=";
  };
}
