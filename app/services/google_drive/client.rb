module GoogleDrive
  # Les métadonnées d'un fichier Drive, au nom de `google@semisto.org` :
  # `files.get` avec `supportsAllDrives` (sans lui, les fichiers d'un Drive
  # PARTAGÉ répondent 404). Le jeton d'accès est celui de Meet et d'Agenda, dans
  # le même cache (`GoogleMeet::TokenCache`) : il porte ce que porte le jeton de
  # rafraîchissement.
  class Client
    REFRESH_GRANT = "refresh_token".freeze
    DEFAULT_TTL = 3600
    CHAMPS = "name,mimeType,modifiedTime,lastModifyingUser(displayName),thumbnailLink".freeze
    VIGNETTE_MAX = 2.megabytes
    # La vignette vient d'une adresse que Google donne ; on ne suit quand même
    # qu'un hôte de Google — jamais une adresse arbitraire avec notre jeton.
    HOTES_VIGNETTE = /(\A|\.)(googleusercontent\.com|google\.com)\z/
    TYPES_IMAGE = %w[image/jpeg image/png image/gif image/webp].freeze

    Fichier = Data.define(:nom, :mime_type, :modifie_le, :modifie_par, :vignette)

    def initialize(transport: Transport.new)
      @transport = transport
    end

    def fichier(id)
      raise NotConfigured unless Config.available?

      donnees = @transport.get_json("#{Config.files_url}/#{CGI.escape(id)}?supportsAllDrives=true&fields=#{CGI.escape(CHAMPS)}",
                                    bearer: access_token)
      Fichier.new(nom: donnees["name"].to_s.squish.truncate(200).presence,
                  mime_type: donnees["mimeType"],
                  modifie_le: (Time.zone.parse(donnees["modifiedTime"].to_s) rescue nil),
                  modifie_par: donnees.dig("lastModifyingUser", "displayName").presence,
                  vignette: vignette(donnees["thumbnailLink"]))
    rescue ApiError => e
      # Un jeton d'accès peut avoir été révoqué entre-temps : le prochain essai
      # repart d'un échange neuf (même geste que Meet et Agenda).
      GoogleMeet::TokenCache.reset! if e.code.in?(%w[invalid_grant UNAUTHENTICATED authError])
      raise
    end

    private

    # La vignette n'existe qu'avec un droit sur le CONTENU (`drive.readonly`) ;
    # avec le seul droit sur les métadonnées, Google n'en donne pas, et la carte
    # vit sans image. Un échec ici n'empêche jamais la carte.
    def vignette(adresse)
      return nil if adresse.blank?

      uri = URI.parse(adresse)
      return nil unless uri.is_a?(URI::HTTPS) && uri.host.to_s.downcase.match?(HOTES_VIGNETTE)

      image = @transport.get_binaire(adresse, bearer: access_token, max_octets: VIGNETTE_MAX)
      return nil unless image.content_type.in?(TYPES_IMAGE) && image.corps.bytesize < VIGNETTE_MAX

      image
    rescue ApiError, URI::Error
      nil
    end

    def access_token
      GoogleMeet::TokenCache.fetch(GoogleMeet::Config.fingerprint) do
        reponse = @transport.post_form(GoogleMeet::Config.token_url,
                                       "grant_type" => REFRESH_GRANT,
                                       "client_id" => GoogleMeet::Config.client_id,
                                       "client_secret" => GoogleMeet::Config.client_secret,
                                       "refresh_token" => GoogleMeet::Config.refresh_token)
        jeton = reponse["access_token"].presence or raise ApiError, "Google n'a pas renvoyé de jeton d'accès"
        duree = reponse["expires_in"].to_i
        [ jeton, duree.positive? ? duree : DEFAULT_TTL ]
      end
    end
  end
end
