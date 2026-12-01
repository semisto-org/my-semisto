module Oauth
  # UN CLIENT OAUTH SANS TABLE.
  #
  # L'enregistrement dynamique (RFC 7591) est ouvert à tous — c'est ce qui
  # permet à Claude de se connecter sans qu'un admin crée quoi que ce soit. Il
  # n'y a donc rien à « retenir » d'un client : son nom et ses adresses de
  # retour voyagent DANS son `client_id`, signé par l'application. Un
  # `client_id` falsifié ou retouché ne se vérifie pas, et c'est tout.
  #
  # Un client qui demande à s'authentifier (`client_secret_post|basic`) reçoit
  # un secret DÉRIVÉ de son `client_id` (HMAC) : lui non plus n'est stocké nulle
  # part, et il se recalcule à l'échange.
  class Client
    SECRET_METHODS = %w[client_secret_post client_secret_basic].freeze
    FORBIDDEN_SCHEMES = %w[javascript data file vbscript about blob].freeze
    LOOPBACK_HOSTS = %w[localhost 127.0.0.1 [::1] ::1].freeze

    class InvalidMetadata < StandardError; end

    attr_reader :client_id, :name, :redirect_uris, :auth_method

    def initialize(client_id:, name:, redirect_uris:, auth_method:)
      @client_id = client_id
      @name = name
      @redirect_uris = redirect_uris
      @auth_method = auth_method
    end

    def self.register(metadata)
      uris = Array(metadata["redirect_uris"]).map(&:to_s)
      raise InvalidMetadata, "redirect_uris" if uris.empty? || uris.size > 10
      uris.each { |uri| raise InvalidMetadata, "redirect_uris" unless acceptable_redirect_uri?(uri) }

      name = metadata["client_name"].to_s.strip.truncate(80).presence || "Client MCP"
      auth_method = metadata["token_endpoint_auth_method"].to_s
      auth_method = "none" unless SECRET_METHODS.include?(auth_method)

      client_id = verifier.generate({ "n" => name, "r" => uris, "a" => auth_method }, purpose: :oauth_client)
      new(client_id: client_id, name: name, redirect_uris: uris, auth_method: auth_method)
    end

    def self.find(client_id)
      data = verifier.verified(client_id.to_s, purpose: :oauth_client)
      return nil unless data.is_a?(Hash)
      new(client_id: client_id, name: data["n"], redirect_uris: Array(data["r"]), auth_method: data["a"])
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      nil
    end

    def self.acceptable_redirect_uri?(uri)
      parsed = URI.parse(uri)
      return false if parsed.scheme.blank? || parsed.fragment.present?
      scheme = parsed.scheme.downcase
      return false if FORBIDDEN_SCHEMES.include?(scheme)
      return parsed.host.present? if scheme == "https"
      return LOOPBACK_HOSTS.include?(parsed.host.to_s.downcase) if scheme == "http"
      true # schéma privé d'une app native (RFC 8252 §7.1)
    rescue URI::InvalidURIError
      false
    end

    def confidential? = SECRET_METHODS.include?(auth_method)

    def secret
      OpenSSL::HMAC.hexdigest("SHA256", self.class.secret_key, client_id)
    end

    def secret_matches?(candidate)
      candidate.present? && ActiveSupport::SecurityUtils.secure_compare(secret, candidate.to_s)
    end

    # Correspondance exacte ; sur l'adresse de bouclage, le port peut changer
    # d'une ouverture à l'autre (RFC 8252 §7.3).
    def redirect_uri_allowed?(uri)
      return false if uri.blank?
      return true if redirect_uris.include?(uri)
      candidate = URI.parse(uri)
      return false unless candidate.scheme == "http" && LOOPBACK_HOSTS.include?(candidate.host.to_s.downcase)
      redirect_uris.any? do |registered|
        r = URI.parse(registered)
        r.scheme == "http" && r.host == candidate.host && r.path == candidate.path && r.query == candidate.query
      end
    rescue URI::InvalidURIError
      false
    end

    def self.verifier
      @verifier ||= ActiveSupport::MessageVerifier.new(
        Rails.application.key_generator.generate_key("terranova mcp oauth client", 32),
        digest: "SHA256", serializer: JSON, url_safe: true
      )
    end

    def self.secret_key
      @secret_key ||= Rails.application.key_generator.generate_key("terranova mcp oauth client secret", 32)
    end
  end
end
