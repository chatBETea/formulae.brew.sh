#!/usr/bin/env ruby
# frozen_string_literal: true

# Publishes a detached-payload JWS signature next to each aggregate JSON file,
# so clients can verify the catalog was published by us and not tampered with.
#
# Adapted from Homebrew/formulae.brew.sh. Two differences:
#   1. It no-ops cleanly when no key is configured, so forks and PRs still build.
#   2. The file list is derived, not hardcoded.
#
# References:
#   RFC 7515 - JSON Web Signature (JWS)
#   RFC 7797 - JWS Unencoded Payload Option
#
# Generate a key pair with:
#   openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -out private.pem
#   openssl rsa -in private.pem -pubout -out public.pem
# Store private.pem as the JWS_SIGNING_KEY repository secret.

require "base64"
require "json"
require "openssl"
require "pathname"

ROOT = Pathname(__dir__).parent.freeze

key_pem = ENV["JWS_SIGNING_KEY"]
key_id  = ENV["JWS_SIGNING_KEY_ID"]

if key_pem.nil? || key_pem.strip.empty?
  puts "No JWS_SIGNING_KEY configured; skipping API signing."
  exit 0
end

abort "JWS_SIGNING_KEY is set but JWS_SIGNING_KEY_ID is not." if key_id.nil? || key_id.strip.empty?

private_key = begin
  OpenSSL::PKey::RSA.new(key_pem)
rescue OpenSSL::PKey::RSAError => e
  abort "JWS_SIGNING_KEY could not be parsed: #{e.message}"
end

paths = [ROOT/"_site/api/catalog.json"].select(&:exist?)
abort "Nothing to sign: _site/api/catalog.json is missing." if paths.empty?

paths.each do |path|
  data_string = path.read

  header = {
    # RSA-PSS with SHA-512; see RFC 7518 (3.5).
    "alg":  "PS512",
    # Standard JWS base64url-encodes the payload. We do not need that and raw
    # payloads compress better. RFC 7797 (3) defines this option.
    "b64":  false,
    # Required by RFC 7797 (6): tells clients not to parse this if they do not
    # understand what `b64` means.
    "crit": ["b64"],
  }
  header_base64 = Base64.urlsafe_encode64(header.to_json) # RFC 7515 (3).

  signing_input = "#{header_base64}.#{data_string}" # RFC 7797 (3).
  signature_data = Base64.urlsafe_encode64(
    private_key.sign_pss("SHA512", signing_input, salt_length: :digest, mgf1_hash: "SHA512"),
  )

  # RFC 7515 (7.2.1).
  signed = {
    "payload":    data_string,
    "signatures": [
      {
        "protected": header_base64,
        # Clients filter by key ID, which is what allows a key to be rotated
        # with a transition period where both signatures are published.
        "header":    { "kid": key_id },
        "signature": signature_data,
      },
    ],
  }

  out = path.dirname/"#{path.basename('.json')}.jws.json"
  out.write(signed.to_json)
  puts "Signed #{path.relative_path_from(ROOT)} -> #{out.relative_path_from(ROOT)}"
end
