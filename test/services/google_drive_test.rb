require "test_helper"

# Les aperçus des liens Google — reconnaître un lien à son adresse, puis lire
# les métadonnées du fichier par l'API Drive, sans jamais appeler Google.
class GoogleDriveTest < ActiveSupport::TestCase
  IDENTIFIANTS = { "GOOGLE_MEET_CLIENT_ID" => "1234-abc.apps.googleusercontent.com",
                   "GOOGLE_MEET_CLIENT_SECRET" => "GOCSPX-un-secret",
                   "GOOGLE_MEET_REFRESH_TOKEN" => "1//04-un-jeton-tres-long" }.freeze
  ID = "1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789abcdEf".freeze

  setup { GoogleMeet::TokenCache.reset! }
  teardown { GoogleMeet::TokenCache.reset! }

  # ── L'adresse ───────────────────────────────────────────────────────────────

  test "chaque genre de lien Google se reconnaît, avec son identifiant" do
    {
      "https://docs.google.com/document/d/#{ID}/edit?usp=drive_link" => "document",
      "https://docs.google.com/spreadsheets/d/#{ID}/edit#gid=0" => "tableur",
      "https://docs.google.com/presentation/d/#{ID}/edit" => "presentation",
      "https://docs.google.com/forms/d/#{ID}/edit" => "formulaire",
      "https://docs.google.com/drawings/d/#{ID}/edit" => "dessin",
      "https://docs.google.com/document/u/1/d/#{ID}/edit" => "document",
      "https://drive.google.com/file/d/#{ID}/view?usp=sharing" => "fichier",
      "https://drive.google.com/open?id=#{ID}" => "fichier",
      "https://drive.google.com/drive/folders/#{ID}" => "dossier",
      "https://drive.google.com/drive/u/0/folders/#{ID}" => "dossier"
    }.each do |url, genre|
      lien = GoogleDrive::Lien.depuis(url)
      assert lien, "#{url} devrait être reconnu"
      assert_equal genre, lien.genre, url
      assert_equal ID, lien.id, url
    end
  end

  test "ce qui n'est pas un document Google n'est pas reconnu" do
    [ "https://docs.google.com/forms/d/e/1FAIpQLSf-un-formulaire-publie/viewform",
      "https://drive.google.com/drive/my-drive", "https://exemple.org/document/d/#{ID}",
      "https://www.google.com/search?q=semisto", "pas une adresse" ].each do |url|
      assert_nil GoogleDrive::Lien.depuis(url), url
    end
  end

  test "l'aperçu intégré pointe vers la page d'aperçu de Google" do
    assert_equal "https://docs.google.com/document/d/#{ID}/preview",
                 GoogleDrive::Lien.depuis("https://docs.google.com/document/d/#{ID}/edit").adresse_integree
    assert_equal "https://docs.google.com/spreadsheets/d/#{ID}/preview",
                 GoogleDrive::Lien.depuis("https://docs.google.com/spreadsheets/d/#{ID}/edit").adresse_integree
    assert_equal "https://drive.google.com/file/d/#{ID}/preview",
                 GoogleDrive::Lien.depuis("https://drive.google.com/open?id=#{ID}").adresse_integree
    assert_equal "https://drive.google.com/embeddedfolderview?id=#{ID}#list",
                 GoogleDrive::Lien.depuis("https://drive.google.com/drive/folders/#{ID}").adresse_integree
    assert_equal "Google Sheets", GoogleDrive::Lien.depuis("https://docs.google.com/spreadsheets/d/#{ID}").service
  end

  # ── L'API ───────────────────────────────────────────────────────────────────

  test "sans jeton : NotConfigured, sans appel" do
    double = Double.new
    avec_env(IDENTIFIANTS.transform_values { nil }) do
      assert_raises(GoogleDrive::NotConfigured) { GoogleDrive::Client.new(transport: double).fichier(ID) }
    end
    assert_empty double.appels
  end

  test "avec jeton : files.get sur les Drive partagés, métadonnées seulement" do
    double = Double.new
    fichier = avec_env(IDENTIFIANTS) { GoogleDrive::Client.new(transport: double).fichier(ID) }

    assert_equal "Synthèse des ateliers de design", fichier.nom
    assert_equal "Eric", fichier.modifie_par
    assert_equal Date.new(2026, 9, 18), fichier.modifie_le.to_date
    assert_nil fichier.vignette

    jeton, appel = double.appels
    assert_equal "refresh_token", jeton[:params]["grant_type"]
    assert_match %r{\Ahttps://www\.googleapis\.com/drive/v3/files/#{ID}\?}, appel[:url]
    assert_includes appel[:url], "supportsAllDrives=true"
    assert_equal "jeton-acces", appel[:bearer]
  end

  test "la vignette n'est suivie que vers un hôte de Google" do
    double = Double.new(vignette: "https://evil.example.org/x.png")
    fichier = avec_env(IDENTIFIANTS) { GoogleDrive::Client.new(transport: double).fichier(ID) }
    assert_nil fichier.vignette
    assert_equal 2, double.appels.size

    double = Double.new(vignette: "https://lh3.googleusercontent.com/drive-storage/abc=s220")
    fichier = avec_env(IDENTIFIANTS) { GoogleDrive::Client.new(transport: double).fichier(ID) }
    assert_equal "image/png", fichier.vignette.content_type
  end

  test "un refus de Google ne fuit jamais le secret" do
    double = Double.new(refus: -> { GoogleDrive::ApiError.new("403 refusé GOCSPX-un-secret", code: "forbidden") })
    erreur = avec_env(IDENTIFIANTS) do
      assert_raises(GoogleDrive::ApiError) { GoogleDrive::Client.new(transport: double).fichier(ID) }
    end
    assert_not_includes erreur.message, "GOCSPX-un-secret"
  end

  class Double
    attr_reader :appels

    def initialize(vignette: nil, refus: nil)
      @appels = []
      @vignette = vignette
      @refus = refus
    end

    def post_form(url, params)
      @appels << { type: :form, url:, params: }
      { "access_token" => "jeton-acces", "expires_in" => 3599 }
    end

    def get_json(url, bearer:)
      @appels << { type: :json, url:, bearer: }
      raise @refus.call if @refus

      { "name" => "Synthèse des ateliers de design", "mimeType" => "application/vnd.google-apps.document",
        "modifiedTime" => "2026-09-18T07:19:00.000Z", "lastModifyingUser" => { "displayName" => "Eric" },
        "thumbnailLink" => @vignette }.compact
    end

    def get_binaire(url, bearer:, max_octets:)
      @appels << { type: :binaire, url:, bearer: }
      GoogleDrive::Transport::Binaire.new(content_type: "image/png", corps: "PNG")
    end
  end

  private

  def avec_env(valeurs)
    avant = valeurs.keys.index_with { |cle| ENV[cle] }
    valeurs.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
    yield
  ensure
    avant.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
  end
end
