require "net/http"
require "json"
require "uri"
require "base64"

# 2026-10-27 — petit client de l'API Recommand.eu (Peppol), isolé pour la
# testabilité, (lambda `http:` injectable). Porte UNIQUEMENT : URL de base,
# authentification Basic (clé + secret), corps JSON et lecture des erreurs.
# Aucune logique métier ici : ce qu'on envoie se construit ailleurs.
#
# Sécurité : le secret voyage en en-tête Basic, jamais dans une URL ni dans un
# message d'erreur.
#
# Injectable en test : `http` est un callable `(verb, uri, headers, body) →
# [code Integer, corps String]` qui remplace Net::HTTP.
class RecommandClient
  READ_TIMEOUT = 60 # un envoi Peppol attend la réponse du point d'accès d'en face

  class Error < StandardError
    attr_reader :status, :errors, :payload

    def initialize(message, status: nil, errors: {}, payload: {})
      super(message)
      @status = status
      @errors = errors || {}
      @payload = payload || {}
    end

    # Les messages de validation, à plat (« buyer.vatNumber : invalide »).
    def details
      Array(errors).flat_map { |field, messages| Array(messages).map { |m| field.to_s == "root" ? m.to_s : "#{field} : #{m}" } }
    end
  end

  # `company_id` : l'entreprise qui émet (une structure peut avoir la sienne).
  def self.from_config(company_id: RecommandConfig.company_id, http: nil)
    new(api_key: RecommandConfig.api_key, api_secret: RecommandConfig.api_secret,
        company_id: company_id, base_url: RecommandConfig.base_url, http: http)
  end

  attr_reader :company_id

  def initialize(api_key:, api_secret:, company_id:, base_url: RecommandConfig::DEFAULT_BASE_URL, http: nil)
    raise ArgumentError, "clé API Recommand manquante" if api_key.blank?
    raise ArgumentError, "secret API Recommand manquant" if api_secret.blank?
    raise ArgumentError, "identifiant d'entreprise Recommand manquant" if company_id.blank?
    @api_key = api_key
    @api_secret = api_secret
    @company_id = company_id
    @base_url = base_url
    @http = http
  end

  # Les clés sont-elles acceptées ? (`GET /api/core/auth/verify`)
  def authenticated?
    request(:get, "/api/core/auth/verify")["success"] == true
  rescue Error => e
    raise unless e.status == 401
    false
  end

  # Le destinataire est-il inscrit sur Peppol ? Une adresse inconnue n'est pas une
  # erreur : `isValid` vaut false.
  def verify_recipient(peppol_address)
    request(:post, "/api/v1/verify", { peppolAddress: peppol_address })
  end

  # Envoie un document (facture, note de crédit) : par Peppol, par email ou les
  # deux. `recipient: nil` = email seulement. Rend la réponse telle quelle (id du
  # document chez Recommand, `deliveryStatus`, `deliveries`).
  def send_document(document_type:, document:, recipient:, email: nil)
    body = { recipient: recipient, documentType: document_type, document: document }
    body[:email] = email if email.present?
    request(:post, "/api/v1/#{company_id}/send", body)
  end

  # Produit le XML que l'envoi produirait, validé, sans rien transmettre ni
  # facturer : le contrôle à blanc avant d'émettre.
  def generate(document_type:, document:, recipient: nil)
    request(:post, "/api/v1/#{company_id}/generate", { recipient: recipient, documentType: document_type, document: document })
  end

  # Un document (envoyé ou reçu), avec son contenu lu (`parsed`) et ses livraisons.
  def document(document_id)
    request(:get, "/api/v1/documents/#{URI.encode_www_form_component(document_id.to_s)}")["document"]
  end

  # Les documents reçus non lus de l'entreprise (non paginé, d'où `mark_as_read`).
  def inbox
    payload = request(:get, "/api/v1/inbox", nil, { companyId: company_id })
    Array(payload["documents"])
  end

  # Le rendu PDF d'un document (reçu sans PDF joint) : des octets, pas du JSON.
  def render_pdf(document_id)
    uri = URI.parse("#{base_url}/api/v1/documents/#{URI.encode_www_form_component(document_id.to_s)}/render/pdf")
    code, raw = transport(:get, uri, auth_headers.merge("Accept" => "application/pdf"), nil)
    raise Error.new("Recommand a répondu #{code} sur #{uri.path}", status: code) unless code.between?(200, 299)
    raw
  end

  def mark_as_read(document_id)
    request(:post, "/api/v1/documents/#{URI.encode_www_form_component(document_id.to_s)}/mark-as-read", { read: true })
  end

  private

  attr_reader :api_key, :api_secret, :base_url, :http

  def request(verb, path, body = nil, query = {})
    uri = URI.parse("#{base_url}#{path}")
    uri.query = URI.encode_www_form(query) if query.present?
    headers = auth_headers.merge("Accept" => "application/json")
    headers["Content-Type"] = "application/json" if body
    code, raw = transport(verb, uri, headers, body && JSON.generate(body))
    payload = parse(raw, path)
    return payload if code.between?(200, 299)

    # Jamais l'URL complète ni les en-têtes dans le message : pas de fuite de clé.
    raise Error.new("Recommand a répondu #{code} sur #{uri.path}", status: code,
                    errors: payload["errors"], payload: payload)
  end

  def auth_headers = { "Authorization" => "Basic #{Base64.strict_encode64("#{api_key}:#{api_secret}")}" }

  def parse(raw, path)
    return {} if raw.blank?
    JSON.parse(raw)
  rescue JSON::ParserError => e
    raise Error, "réponse Recommand illisible (#{path}) : #{e.message}"
  end

  def transport(verb, uri, headers, body)
    return http.call(verb, uri, headers, body) if http

    client = Net::HTTP.new(uri.host, uri.port)
    client.use_ssl = uri.scheme == "https"
    client.read_timeout = READ_TIMEOUT
    klass = { get: Net::HTTP::Get, post: Net::HTTP::Post, delete: Net::HTTP::Delete }.fetch(verb)
    req = klass.new(uri, headers)
    req.body = body if body
    response = client.request(req)
    [ response.code.to_i, response.body ]
  end
end
