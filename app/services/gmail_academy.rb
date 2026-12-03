# 2026-10-24 — ENVOYER UN EMAIL DEPUIS LE GMAIL DE formations@semisto.org.
#
# Les emails écrits aux participant·es d'une session (`TrainingMessage`) doivent
# ressembler à un email envoyé à la main depuis Gmail (demande de Michael). Le
# plus sûr pour ça, c'est de les envoyer VRAIMENT depuis Gmail : signés par
# Google pour semisto.org (meilleure arrivée en boîte de réception), visibles
# dans les Envoyés de formations@, et les réponses y arrivent naturellement.
#
# ── Un jeton À PART, pour UN compte et UN droit ─────────────────────────────
# Même raisonnement que `GoogleMeet::Config` (Plans/GoogleMeet.md) : pas de
# compte de service en délégation de domaine (un passe-partout qui pourrait
# écrire au nom de n'importe quel @semisto.org), mais un jeton de
# rafraîchissement obtenu UNE fois, connecté en formations@semisto.org, avec le
# seul scope `gmail.send` — il peut ENVOYER, jamais lire la boîte. Et pas le
# jeton de google@semisto.org élargi : Plans/GoogleMeet.md § « Ce qu'on
# N'ajoute PAS au jeton » refuse exactement ça, et les Envoyés seraient alors
# ceux de google@, pas ceux de formations@.
#
# L'identifiant client OAuth (et son secret) est celui de Meet/Agenda/Drive : le
# même client « Application de bureau » du projet Google Cloud workspace-stuff.
# Seul le jeton change. Marche à suivre : `Plans/GmailAcademy.md`.
#
#   GMAIL_ACADEMY_REFRESH_TOKEN   le jeton de formations@semisto.org (gmail.send)
#   GMAIL_ACADEMY_SENDER          l'adresse d'envoi (défaut formations@semisto.org)
#
# Sans jeton, rien ne casse : `TrainingMessages::Delivery` repasse par le mailer
# de l'app, avec formations@ en copie.
module GmailAcademy
  class Error < StandardError
    def initialize(message = nil)
      message.nil? ? super() : super(Config.caviarder(message))
    end
  end

  class NotConfigured < Error
    def initialize(missing = Config.missing)
      super("Gmail (formations@) n'est pas configuré : #{Array(missing).join(' · ')}")
    end
  end

  class ApiError < Error
    def initialize(message = nil, code: nil)
      @code = code
      super(message)
    end

    attr_reader :code
  end

  module Config
    DEFAULT_SEND_URL = "https://gmail.googleapis.com/gmail/v1/users/me/messages/send".freeze
    SCOPE = "https://www.googleapis.com/auth/gmail.send".freeze

    module_function

    def client_id = GoogleMeet::Config.client_id
    def client_secret = GoogleMeet::Config.client_secret
    def refresh_token = ENV["GMAIL_ACADEMY_REFRESH_TOKEN"].presence
    def sender = ENV["GMAIL_ACADEMY_SENDER"].presence || ExperienceMailer::ACADEMY_INBOX
    def send_url = ENV.fetch("GMAIL_ACADEMY_SEND_URL", DEFAULT_SEND_URL)
    def token_url = GoogleMeet::Config.token_url

    def missing
      manquants = []
      manquants << "identifiant client OAuth (GOOGLE_MEET_CLIENT_ID)" if client_id.blank?
      manquants << "secret du client OAuth (GOOGLE_MEET_CLIENT_SECRET)" if client_secret.blank?
      manquants << "jeton de formations@ (GMAIL_ACADEMY_REFRESH_TOKEN)" if refresh_token.blank?
      manquants
    end

    def available? = missing.empty?

    def fingerprint
      OpenSSL::Digest::SHA256.hexdigest([ client_id, client_secret, refresh_token, token_url ].join(" "))
    end

    # Aucun secret ne sort d'un message d'erreur, même recopié par Google.
    def caviarder(texte)
      [ client_secret, refresh_token ].compact_blank.reduce(texte.to_s) do |resultat, secret|
        resultat.gsub(secret, "[secret caviardé]")
      end
    end
  end

  # Le jeton d'accès (~1 h), gardé en mémoire du processus. Pas celui de
  # `GoogleMeet::TokenCache` : il ne tient qu'UN jeton, celui de google@, et les
  # deux comptes se l'arracheraient à chaque envoi.
  @verrou = Mutex.new
  @entree = nil
  MARGE = 60

  # Le transport vers Google, remplaçable : les tests y posent un double (aucun
  # test n'appelle Google).
  mattr_accessor :transport

  module_function

  # Envoie un `Mail::Message` tel quel (en-têtes, pièces jointes, Cci compris) et
  # rend l'id Gmail du message envoyé.
  def deliver!(mail)
    raise NotConfigured unless Config.available?

    mail[:bcc].include_in_headers = true if mail[:bcc]
    raw = Base64.urlsafe_encode64(mail.encoded, padding: false)
    reponse = tuyau.post_json(Config.send_url, { raw: raw }, bearer: access_token)
    reponse["id"].presence or raise ApiError, "Gmail n'a pas renvoyé d'identifiant de message"
  rescue GoogleMeet::ApiError => e
    reset_token!
    raise traduire(e)
  end

  def reset_token! = @verrou.synchronize { @entree = nil }

  def tuyau = transport || GoogleMeet::Transport.new

  def access_token(maintenant: Time.now.to_i)
    @verrou.synchronize do
      entree = @entree
      if entree && entree[:empreinte] == Config.fingerprint && entree[:expire_le] > maintenant + MARGE
        entree[:jeton]
      else
        reponse = tuyau.post_form(Config.token_url,
                                  "grant_type" => "refresh_token",
                                  "client_id" => Config.client_id,
                                  "client_secret" => Config.client_secret,
                                  "refresh_token" => Config.refresh_token)
        jeton = reponse["access_token"].presence or raise ApiError, "Google n'a pas renvoyé de jeton d'accès"
        duree = reponse["expires_in"].to_i
        @entree = { empreinte: Config.fingerprint, jeton: jeton, expire_le: maintenant + (duree.positive? ? duree : 3600) }
        jeton
      end
    end
  end

  # Les refus qu'on rencontre en vrai, traduits en geste à refaire.
  def traduire(erreur)
    explication = case erreur.code
    when "invalid_grant"
      "le jeton Gmail de formations@ n'est plus valable (révoqué, mot de passe changé ou consentement retiré) : " \
      "il faut en refaire un (Plans/GmailAcademy.md)"
    when "invalid_client", "unauthorized_client"
      "l'identifiant client OAuth ou son secret ne sont pas les bons (GOOGLE_MEET_CLIENT_ID / GOOGLE_MEET_CLIENT_SECRET)"
    when "ACCESS_TOKEN_SCOPE_INSUFFICIENT", "insufficient_scope", "PERMISSION_DENIED"
      "le jeton n'a pas le droit d'envoyer (scope #{Config::SCOPE}), ou l'API Gmail n'est pas activée " \
      "dans le projet Google Cloud workspace-stuff"
    end
    message = explication ? "#{explication} · Google dit : #{erreur.message}" : erreur.message
    ApiError.new(message, code: erreur.code)
  end
end
