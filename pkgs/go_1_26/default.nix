{ go_1_26, fetchurl }:

go_1_26.overrideAttrs rec {
  version = "1.26.11";
  src = fetchurl {
    url = "https://go.dev/dl/go${version}.src.tar.gz";
    hash = "sha256-1EEBsP8n7SpMda1GwXucdDWSCeLrLKfJ32y0/baOGWk=";
  };
}
