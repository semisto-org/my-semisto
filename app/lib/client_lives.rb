require "net/http"
require "json"
require "uri"

# 2026-10-28 — VIES, le registre TVA de la Commission européenne (Michael : « sur
# Billit et OkiOki, quand on rentre le numéro de TVA, ça récupère l'adresse »).
# Un n° de TVA → le nom et l'adresse du siège tels que l'État membre les publie.
# Public, gratuit, sans clé. Recommand ne donne pas d'adresse postale : son
# annuaire Peppol ne porte que le nom et l'adresse Peppol.
#
# VIES est capricieux : l'État membre peut être indisponible ou saturé
# (`MS_UNAVAILABLE`, `MS_MAX_CONCURRENT_REQ`). On réessaie une fois, puis on
# rend nil : la fiche se remplit alors à la main, comme avant.
#
# Injectable en test : `http` est un callable `(uri) → [code Integer, corps String]`.
class ClientLives
  BASE_URL = "https://ec.europa.eu/taxation_customs/vies/rest-api/ms".freeze
  TIMEOUT = 8
  RETRYABLE = %w[MS_UNAVAILABLE MS_MAX_CONCURRENT_REQ GLOBAL_MAX_CONCURRENT_REQ SERVICE_UNAVAILABLE TIMEOUT].freeze
  BLANK = "---".freeze

  Result = Data.define(:valid, :name, :street, :postal_code, :city, :country)

  class << self
    attr_accessor :default_http # le crochet des tests (aucun réseau sous test)
  end

  def initialize(http: nil, pause: 1.0)
    @http = http || self.class.default_http
    @pause = pause
  end

  # nil quand VIES ne répond pas ; un Result `valid: false` quand le numéro
  # n'existe pas.
  def lookup(vat_number)
    number = VatNumber.normalize(vat_number)
    return nil unless number && VatNumber.valid?(number)

    country = number[0, 2]
    country = "EL" if country == "GR" # VIES dit EL pour la Grèce
    uri = URI.parse("#{BASE_URL}/#{country}/vat/#{URI.encode_www_form_component(number[2..])}")
    payload = fetch(uri)
    if retryable?(payload)
      sleep(@pause)
      payload = fetch(uri)
    end
    return nil if payload.nil? || retryable?(payload)

    build(payload, number[0, 2])
  end

  # « Rue de la Forêt 1\n5530 Yvoir » → rue, code postal, ville. La dernière ligne
  # porte le code postal et la ville ; les précédentes, la rue.
  def self.split_address(address, country)
    lines = address.to_s.split(/\r?\n/).map(&:strip).reject { _1.empty? || _1 == BLANK }
    return [ nil, nil, nil ] if lines.empty?

    last = lines.last
    postal = country == "NL" ? /\A(\d{4}\s?[A-Z]{2})\s+(.+)\z/ : /\A((?:[A-Z]{1,2}-)?\d{4,5})\s+(.+)\z/
    if (m = last.match(postal)) && lines.size > 1
      [ lines[0..-2].join(", "), m[1], m[2] ]
    else
      [ lines.join(", "), nil, nil ]
    end
  end

  private

  def build(payload, country)
    return Result.new(valid: false, name: nil, street: nil, postal_code: nil, city: nil, country: country) unless payload["isValid"] == true

    name = payload["name"].to_s.strip
    street, postal_code, city = self.class.split_address(payload["address"], country)
    Result.new(valid: true, name: (name == BLANK ? nil : name.presence), street: street, postal_code: postal_code,
               city: city, country: country)
  end

  def retryable?(payload)
    payload.is_a?(Hash) && payload["isValid"] != true && RETRYABLE.include?(payload["userError"].to_s)
  end

  def fetch(uri)
    code, raw = transport(uri)
    return nil unless code.between?(200, 299)
    JSON.parse(raw)
  rescue JSON::ParserError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
    nil
  end

  def transport(uri)
    return @http.call(uri) if @http

    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |client|
      response = client.request(Net::HTTP::Get.new(uri, "Accept" => "application/json"))
      [ response.code.to_i, response.body ]
    end
  end
end
