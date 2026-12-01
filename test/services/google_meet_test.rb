require "test_helper"

# T9 Réunions (ISC-821, #997) — GOOGLE MEET, sans jamais appeler Google.
#
# Quatre choses s'y prouvent, et ce sont exactement celles que la tranche
# impose (les identifiants n'existent pas encore, et l'auth passe par un jeton
# OAuth de rafraîchissement — jamais par une clé de compte de service, cf.
# `GoogleMeet::Config` et `Plans/GoogleMeet.md`) :
#   • L'ABSENCE DE CONFIGURATION est un état de première classe — `missing`
#     NOMME les variables qui manquent, `available?` répond false, et rien ne
#     lève une exception nue (même patron que `Transcription::Chain`, T7) ;
#   • CONFIGURATION PRÉSENTE, l'appel est BIEN FORMÉ — un POST form-encodé sur
#     `https://oauth2.googleapis.com/token`, `grant_type=refresh_token`, avec
#     l'identifiant client, son secret et le jeton de rafraîchissement, puis un
#     POST sur `/v2/spaces` porteur du jeton reçu. Vérifié contre un DOUBLE de
#     transport, jamais contre le réseau ;
#   • LE JETON D'ACCÈS EST MIS EN CACHE le temps de sa validité — un échange
#     pour trois liens, et une rotation d'identifiants qui invalide le cache ;
#   • UN REFUS DE GOOGLE donne un message lisible qui dit quoi refaire, et ne
#     fuit JAMAIS un secret.
class GoogleMeetTest < ActiveSupport::TestCase
  CLIENT_ID = "1234567890-abcdefg.apps.googleusercontent.com".freeze
  CLIENT_SECRET = "GOCSPX-un-secret-de-client-oauth".freeze
  REFRESH_TOKEN = "1//04-un-jeton-de-rafraichissement-tres-long".freeze

  setup { GoogleMeet::TokenCache.reset! }
  teardown { GoogleMeet::TokenCache.reset! }

  # ── L'absence, nommément ────────────────────────────────────────────────────

  test "sans identifiants : indisponible, et la liste NOMME les trois variables" do
    sans_configuration do
      assert_not GoogleMeet::Config.available?
      manquants = GoogleMeet::Config.missing
      assert_equal 3, manquants.size
      assert_match(/GOOGLE_MEET_CLIENT_ID/, manquants[0])
      assert_match(/GOOGLE_MEET_CLIENT_SECRET/, manquants[1])
      assert_match(/GOOGLE_MEET_REFRESH_TOKEN/, manquants[2])
    end
  end

  test "une seule variable manquante : elle seule est nommée" do
    avec_identifiants("GOOGLE_MEET_REFRESH_TOKEN" => nil) do
      assert_equal [ "jeton de rafraîchissement (GOOGLE_MEET_REFRESH_TOKEN)" ], GoogleMeet::Config.missing
    end
  end

  test "une variable posée à vide vaut une absence, pas une configuration" do
    avec_identifiants("GOOGLE_MEET_CLIENT_SECRET" => "") do
      assert_not GoogleMeet::Config.available?
      assert_includes GoogleMeet::Config.missing, "secret du client OAuth (GOOGLE_MEET_CLIENT_SECRET)"
    end
  end

  test "le client refuse proprement quand rien n'est configuré, en nommant le manque" do
    sans_configuration do
      erreur = assert_raises(GoogleMeet::NotConfigured) { GoogleMeet.creer_espace! }
      assert_match(/GOOGLE_MEET_CLIENT_ID/, erreur.missing.first)
      assert_match(/pas configuré/, erreur.message)
    end
  end

  # ── La configuration présente, et l'appel bien formé ────────────────────────

  test "configuration présente : refresh_token → jeton, puis Meet REST v2, aucun agenda" do
    avec_identifiants do
      assert GoogleMeet::Config.available?, "les trois variables posées doivent suffire — sinon le mode d'emploi ment"
      double = TransportDouble.new
      url = GoogleMeet::Client.new(transport: double).creer_espace!

      assert_equal "https://meet.google.com/abc-defg-hij", url

      # 1. L'échange de jeton : un refresh_token, et rien d'autre. Pas
      #    d'assertion signée, pas de `sub` — donc pas de délégation de domaine.
      jeton = double.appels.first
      assert_equal :form, jeton[:type]
      assert_equal "https://oauth2.googleapis.com/token", jeton[:url]
      assert_equal "refresh_token", jeton[:params]["grant_type"]
      assert_equal CLIENT_ID, jeton[:params]["client_id"]
      assert_equal CLIENT_SECRET, jeton[:params]["client_secret"]
      assert_equal REFRESH_TOKEN, jeton[:params]["refresh_token"]
      assert_nil jeton[:params]["assertion"], "plus aucune assertion JWT : la voie compte de service est morte"

      # 2. L'espace : Meet REST v2, porteur du jeton reçu. AUCUN appel à
      #    l'API Calendar — c'est le point du choix d'API : pas d'événement
      #    fantôme dans l'agenda Google.
      espace = double.appels.second
      assert_equal :json, espace[:type]
      assert_equal "https://meet.googleapis.com/v2/spaces", espace[:url]
      assert_equal "un-jeton-daccès", espace[:bearer]
      assert_equal 2, double.appels.size
      assert_empty double.appels.map { |a| a[:url] }.grep(/calendar/)
    end
  end

  test "les URL sont surchargeables par variable : l'activation ne redéploie rien" do
    avec_identifiants("GOOGLE_MEET_SPACES_URL" => "https://exemple.test/v2/spaces",
                      "GOOGLE_MEET_TOKEN_URL" => "https://exemple.test/token") do
      double = TransportDouble.new
      GoogleMeet::Client.new(transport: double).creer_espace!
      assert_equal "https://exemple.test/token", double.appels.first[:url]
      assert_equal "https://exemple.test/v2/spaces", double.appels.second[:url]
    end
  end

  # ── Le cache du jeton d'accès ───────────────────────────────────────────────

  test "le jeton d'accès est réutilisé : trois liens, UN seul échange" do
    avec_identifiants do
      double = TransportDouble.new
      client = GoogleMeet::Client.new(transport: double)
      3.times { client.creer_espace! }

      assert_equal 1, double.appels.count { |a| a[:type] == :form }, "un seul échange de jeton"
      assert_equal 3, double.appels.count { |a| a[:type] == :json }, "trois espaces créés"
      assert(double.appels.select { |a| a[:type] == :json }.all? { |a| a[:bearer] == "un-jeton-daccès" })
    end
  end

  test "un jeton déjà expiré n'est pas resservi : on rééchange" do
    avec_identifiants do
      double = TransportDouble.new(expires_in: 1)
      client = GoogleMeet::Client.new(transport: double)
      client.creer_espace!
      client.creer_espace!

      assert_equal 2, double.appels.count { |a| a[:type] == :form },
                   "sous la marge de sécurité, le jeton en cache ne vaut plus rien"
    end
  end

  test "identifiants tournés : le cache ne sert JAMAIS le jeton de l'ancien" do
    avec_identifiants do
      GoogleMeet::Client.new(transport: TransportDouble.new).creer_espace!
    end

    avec_identifiants("GOOGLE_MEET_REFRESH_TOKEN" => "1//04-un-jeton-tout-neuf") do
      double = TransportDouble.new(token: "un-autre-jeton")
      GoogleMeet::Client.new(transport: double).creer_espace!
      assert_equal 1, double.appels.count { |a| a[:type] == :form }, "l'empreinte a changé : nouvel échange"
      assert_equal "un-autre-jeton", double.appels.second[:bearer]
    end
  end

  # ── Les refus de Google ─────────────────────────────────────────────────────

  test "invalid_grant : un message qui dit quoi refaire, pas une trace nue" do
    avec_identifiants do
      double = TransportDouble.new(
        erreur: GoogleMeet::ApiError.new("400 Token has been expired or revoked.", code: "invalid_grant")
      )
      erreur = assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }
      assert_match(/n'est plus valable/, erreur.message)
      assert_match(/refaire un/, erreur.message)
      assert_match(/Plans\/GoogleMeet\.md/, erreur.message, "le message doit dire OÙ est la marche à suivre")
      assert_match(/Token has been expired or revoked/, erreur.message, "le détail de Google reste utile")
    end
  end

  test "scope insuffisant : le message nomme le scope à redemander" do
    avec_identifiants do
      double = TransportDouble.new(
        erreur: GoogleMeet::ApiError.new("403 Request had insufficient authentication scopes.",
                                         code: "ACCESS_TOKEN_SCOPE_INSUFFICIENT")
      )
      erreur = assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }
      assert_match(%r{https://www\.googleapis\.com/auth/meetings\.space\.created}, erreur.message)
      assert_match(/API Meet est activée/, erreur.message)
    end
  end

  test "un refus sans slug connu passe tel quel : on n'invente pas d'explication" do
    avec_identifiants do
      double = TransportDouble.new(erreur: GoogleMeet::ApiError.new("500 Internal error", code: "INTERNAL"))
      erreur = assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }
      assert_equal "500 Internal error", erreur.message
    end
  end

  # LE test de fuite : même si Google (ou un intermédiaire) recopiait nos
  # secrets dans son corps d'erreur, ils ne peuvent pas ressortir — le
  # caviardage est à la racine de `GoogleMeet::Error`, pas dans les appelants.
  test "aucun secret ne sort d'un message d'erreur, même recopié par Google" do
    avec_identifiants do
      double = TransportDouble.new(
        erreur: GoogleMeet::ApiError.new(
          "400 client_secret=#{CLIENT_SECRET} refresh_token=#{REFRESH_TOKEN} invalide", code: "invalid_grant"
        )
      )
      erreur = assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }
      assert_no_match(/#{Regexp.escape(CLIENT_SECRET)}/, erreur.message)
      assert_no_match(/#{Regexp.escape(REFRESH_TOKEN)}/, erreur.message)
      assert_match(/secret caviardé/, erreur.message)
    end
  end

  test "après un refus, le jeton en cache est jeté — pas rejoué une heure durant" do
    avec_identifiants do
      double = TransportDouble.new(erreur: GoogleMeet::ApiError.new("401 Invalid Credentials", code: "UNAUTHENTICATED"))
      assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }

      neuf = TransportDouble.new
      GoogleMeet::Client.new(transport: neuf).creer_espace!
      assert_equal 1, neuf.appels.count { |a| a[:type] == :form }, "le refus a vidé le cache"
    end
  end

  # ── ISC-1089 (#1173) — QUI PEUT ENTRER ──────────────────────────────────────
  #
  # Le corps de `spaces.create` était vide, l'espace prenait donc `TRUSTED` par
  # défaut, et quiconque n'est pas sur un compte `@semisto.org` restait en salle
  # d'attente — devant un hôte (`google@semisto.org`) qui n'y est JAMAIS.

  test "ISC-1089 — l'espace est créé OUVERT, avec une configuration EXPLICITE" do
    avec_identifiants do
      double = TransportDouble.new
      GoogleMeet::Client.new(transport: double).creer_espace!

      corps = double.appels.second[:body]
      assert_equal "OPEN", corps.dig(:config, :accessType),
                   "un espace TRUSTED ferait frapper à la porte tous ceux qui ne sont pas du domaine"
      assert_equal "ALL", corps.dig(:config, :entryPointAccess),
                   "on entre depuis n'importe quel point d'entrée Meet, pas seulement ceux de Google"
      assert_not_empty corps, "plus jamais un corps vide : la valeur par défaut de Google n'est pas la nôtre"
    end
  end

  test "ISC-1089 — un refus de Google sur la configuration d'accès est traduit en français" do
    avec_identifiants do
      double = TransportDouble.new(
        erreur: GoogleMeet::ApiError.new("400 Invalid value at 'space.config.access_type'", code: "INVALID_ARGUMENT")
      )
      erreur = assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }
      assert_match(/refuse la configuration d'accès/, erreur.message)
      assert_match(/accessType=OPEN/, erreur.message)
      assert_match(/Qui peut entrer/, erreur.message, "le message doit dire OÙ est la marche à suivre")
      assert_match(/Invalid value at/, erreur.message, "le détail de Google reste utile")
    end
  end

  test "ISC-1089 — une politique Workspace qui interdit les réunions ouvertes se lit, elle aussi" do
    avec_identifiants do
      double = TransportDouble.new(
        erreur: GoogleMeet::ApiError.new("400 Open meetings are not allowed", code: "FAILED_PRECONDITION")
      )
      erreur = assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }
      assert_match(/réunions ouvertes/, erreur.message)
    end
  end

  test "une réponse sans meetingUri est une erreur nommée, pas un lien vide" do
    avec_identifiants do
      double = TransportDouble.new(espace: { "name" => "spaces/xyz" })
      erreur = assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }
      assert_match(/adresse de visio/, erreur.message)
    end
  end

  test "un échange sans access_token est une erreur nommée" do
    avec_identifiants do
      double = TransportDouble.new(token: nil)
      erreur = assert_raises(GoogleMeet::ApiError) { GoogleMeet::Client.new(transport: double).creer_espace! }
      assert_match(/jeton d'accès/, erreur.message)
    end
  end

  # ── L'empreinte : elle indexe, elle ne dit rien ─────────────────────────────

  test "l'empreinte des identifiants ne contient aucun secret" do
    avec_identifiants do
      empreinte = GoogleMeet::Config.fingerprint
      assert_match(/\A[0-9a-f]{64}\z/, empreinte)
      assert_no_match(/#{Regexp.escape(CLIENT_SECRET)}/, empreinte)
      assert_no_match(/#{Regexp.escape(REFRESH_TOKEN)}/, empreinte)
    end
  end

  private

  # Le transport DOUBLÉ : il enregistre la forme des appels et rend ce que
  # Google rendrait. Aucune socket n'est ouverte.
  class TransportDouble
    attr_reader :appels

    def initialize(espace: { "name" => "spaces/xyz", "meetingUri" => "https://meet.google.com/abc-defg-hij" },
                   erreur: nil, token: "un-jeton-daccès", expires_in: 3599)
      @appels = []
      @espace = espace
      @erreur = erreur
      @token = token
      @expires_in = expires_in
    end

    def post_form(url, params)
      @appels << { type: :form, url: url, params: params }
      { "access_token" => @token, "expires_in" => @expires_in }
    end

    def post_json(url, body, bearer:)
      @appels << { type: :json, url: url, body: body, bearer: bearer }
      raise @erreur if @erreur

      @espace
    end
  end

  # Une configuration PRÉSENTE, posée exactement comme le mode d'emploi le dit :
  # trois variables d'environnement. Rien n'est stubé côté `Config` — ce test
  # prouve donc aussi que `Plans/GoogleMeet.md` nomme bien les variables que le
  # code va chercher.
  def avec_identifiants(extra = {}, &block)
    avec_env({ "GOOGLE_MEET_CLIENT_ID" => CLIENT_ID,
               "GOOGLE_MEET_CLIENT_SECRET" => CLIENT_SECRET,
               "GOOGLE_MEET_REFRESH_TOKEN" => REFRESH_TOKEN }.merge(extra), &block)
  end

  def sans_configuration(&block)
    avec_env({ "GOOGLE_MEET_CLIENT_ID" => nil,
               "GOOGLE_MEET_CLIENT_SECRET" => nil,
               "GOOGLE_MEET_REFRESH_TOKEN" => nil }, &block)
  end

  # Le cache du jeton n'est PAS vidé ici : c'est l'empreinte des identifiants
  # qui doit le protéger d'une rotation, et un test le prouve. Le vidage vit au
  # `setup`/`teardown`, pour qu'aucun test n'hérite du jeton d'un autre.
  def avec_env(valeurs)
    avant = valeurs.keys.index_with { |cle| ENV[cle] }
    valeurs.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
    yield
  ensure
    avant.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
  end
end
