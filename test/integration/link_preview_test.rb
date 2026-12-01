require "test_helper"
require "turbo/broadcastable/test_helper"

# Les aperçus riches des liens dans la Messagerie (#1445) : programmés en job à
# l'envoi, remplis sans réseau (transport doublé), rendus sous le message,
# masquables par l'auteur seul.
class LinkPreviewTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Turbo::Broadcastable::TestHelper

  PAGE = <<~HTML.freeze
    <html><head>
      <meta property="og:title" content="Le jardin-forêt d'Yvoir">
      <meta property="og:description" content="Sept strates, zéro bêchage.">
      <meta property="og:site_name" content="Semisto">
      <meta property="og:image" content="https://cdn.exemple.org/foret.png">
    </head></html>
  HTML
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png"))

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    @salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    @lignes = @salon.recordable.lines

    @fetcher_avant = LinkPreview.fetcher
    @appels = appels = []
    LinkPreview.fetcher = LinkPreview::Fetcher.new(
      resolveur: ->(_hote) { [ "93.184.216.34" ] },
      transport: lambda do |uri, _ip, _max|
        appels << uri.to_s
        if uri.host == "cdn.exemple.org"
          [ 200, { "content-type" => "image/png" }, PNG ]
        else
          [ 200, { "content-type" => "text/html" }, PAGE ]
        end
      end
    )
  end

  teardown { LinkPreview.fetcher = @fetcher_avant }

  test "un lien externe programme un job ; le job remplit la carte et la ligne la montre" do
    ligne = nil
    assert_enqueued_with(job: LinkPreviewJob) do
      ligne = @lignes.create!(creator: @moi, body: "Regarde https://exemple.org/jardin, c'est beau.")
    end
    assert_equal "https://exemple.org/jardin", ligne.premier_lien_externe

    # La carte arrive EN DIRECT : la ligne est rediffusée dans le salon.
    diffusions = capture_turbo_stream_broadcasts(@salon.recordable) { perform_enqueued_jobs(only: LinkPreviewJob) }
    assert diffusions.any? { |d| d["action"] == "replace" && d["target"] == "campfire_line_#{ligne.id}" && d.to_html.include?("link-preview") }
    apercu = ligne.reload.link_preview
    assert apercu.ready?
    assert_equal "Le jardin-forêt d'Yvoir", apercu.title
    assert apercu.image.attached?, "l'image est rangée chez nous"

    sign_in_as @moi
    post switch_hub_path(@hub)
    get messagerie_salon_path(@salon)
    assert_select "[data-testid=link-preview]", 1
    assert_select "[data-testid=link-preview-title][href=?]", "https://exemple.org/jardin", text: "Le jardin-forêt d'Yvoir"
    assert_select "[data-testid=link-preview-site]", text: "Semisto"
    assert_select "[data-testid=link-preview-image][src*='/rails/active_storage/']"
  end

  test "la carte est en cache par URL : un second message ne refait pas la requête" do
    @lignes.create!(creator: @moi, body: "https://exemple.org/jardin")
    perform_enqueued_jobs(only: LinkPreviewJob)
    avant = @appels.size

    ping = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    message = ping.ping_messages.create!(creator: @autre, body: "Vu ? https://exemple.org/jardin")
    perform_enqueued_jobs(only: LinkPreviewJob)
    assert_equal avant, @appels.size
    assert_equal LinkPreview.count, 1
    assert_equal 1, message.reload.apercus_visibles.size

    sign_in_as @moi
    post switch_hub_path(@hub)
    get messagerie_ping_path(ping)
    assert_select "[data-testid=link-preview]", 1
  end

  test "pas d'aperçu pour un lien interne ni sans lien, et une page sans titre ne donne rien" do
    assert_no_enqueued_jobs(only: LinkPreviewJob) do
      @lignes.create!(creator: @moi, body: "Voir https://app.semisto.org/projects/12")
      @lignes.create!(creator: @moi, body: "Pas de lien ici")
    end

    LinkPreview.fetcher = LinkPreview::Fetcher.new(resolveur: ->(_) { [ "93.184.216.34" ] },
                                                   transport: ->(*) { [ 200, { "content-type" => "text/html" }, "<p>rien</p>" ] })
    ligne = @lignes.create!(creator: @moi, body: "https://vide.exemple.org/")
    perform_enqueued_jobs(only: LinkPreviewJob)
    assert_nil ligne.reload.link_preview
    assert_equal "failed", LinkPreview.find_by(url_digest: LinkPreview.digest("https://vide.exemple.org/")).status
  end

  test "un lien vers le réseau interne n'est jamais contacté" do
    LinkPreview.fetcher = LinkPreview::Fetcher.new(resolveur: ->(_) { [ "10.0.0.8" ] },
                                                   transport: ->(*) { flunk "le réseau interne a été contacté" })
    ligne = @lignes.create!(creator: @moi, body: "http://intranet.exemple.org/")
    perform_enqueued_jobs(only: LinkPreviewJob)
    assert_nil ligne.reload.link_preview
  end

  test "l'auteur masque l'aperçu ; un autre ne le peut pas ; le masque tient à la modification" do
    ligne = @lignes.create!(creator: @moi, body: "https://exemple.org/jardin")
    perform_enqueued_jobs(only: LinkPreviewJob)
    assert_equal 1, ligne.reload.apercus_visibles.size

    sign_in_as @autre
    post switch_hub_path(@hub)
    delete masquer_apercu_campfire_campfire_line_path(@salon, ligne)
    assert_response :forbidden
    assert_equal 1, ligne.reload.apercus_visibles.size

    sign_in_as @moi
    post switch_hub_path(@hub)
    delete masquer_apercu_campfire_campfire_line_path(@salon, ligne)
    assert_response :redirect
    assert_empty ligne.reload.apercus_visibles
    assert ligne.link_preview_masque?

    assert_no_enqueued_jobs(only: LinkPreviewJob) { ligne.update!(body: "https://exemple.org/autre") }
  end

  test "masquer dans un message direct" do
    ping = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    message = ping.ping_messages.create!(creator: @moi, body: "https://exemple.org/jardin")
    perform_enqueued_jobs(only: LinkPreviewJob)

    sign_in_as @moi
    post switch_hub_path(@hub)
    delete masquer_apercu_ping_ping_message_path(ping, message)
    assert_empty message.reload.apercus_visibles
  end

  test "changer le lien en modifiant le message remplace l'aperçu" do
    ligne = @lignes.create!(creator: @moi, body: "https://exemple.org/jardin")
    perform_enqueued_jobs(only: LinkPreviewJob)
    premier = ligne.reload.link_preview

    assert_enqueued_with(job: LinkPreviewJob, args: [ ligne, "https://exemple.org/verger" ]) do
      ligne.update!(body: "Plutôt https://exemple.org/verger")
    end
    assert_nil ligne.reload.link_preview, "l'ancienne carte part avec l'édition"
    perform_enqueued_jobs(only: LinkPreviewJob)
    refute_equal premier, ligne.reload.link_preview
    assert_equal "https://exemple.org/verger", ligne.link_preview.url
  end

  test "le lien d'un corps riche est lu par son href" do
    ligne = @lignes.create!(creator: @moi, rich_body: %(<div>Voir <a href="https://exemple.org/riche">ce site</a></div>))
    assert_equal "https://exemple.org/riche", ligne.premier_lien_externe
  end

  # ── Les liens Google (Docs, Sheets, Slides, Drive) ──────────────────────────

  IDENTIFIANTS_GOOGLE = { "GOOGLE_MEET_CLIENT_ID" => "1234-abc.apps.googleusercontent.com",
                          "GOOGLE_MEET_CLIENT_SECRET" => "GOCSPX-un-secret",
                          "GOOGLE_MEET_REFRESH_TOKEN" => "1//04-un-jeton" }.freeze

  # L'API Drive, doublée : un jeton, puis les métadonnées d'un document.
  class DriveDouble
    def post_form(*) = { "access_token" => "jeton-acces", "expires_in" => 3599 }

    def get_json(_url, bearer:)
      { "name" => "Synthèse des ateliers de design", "mimeType" => "application/vnd.google-apps.document",
        "modifiedTime" => "2026-09-18T07:19:00.000Z", "lastModifyingUser" => { "displayName" => "Eric" } }
    end
  end

  DOC = "https://docs.google.com/document/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789abcdEf/edit?usp=drive_link".freeze

  test "un lien Google sans jeton : la carte montre le type et l'aperçu intégré, sans toucher la page" do
    ligne = sans_jeton_google do
      ligne = @lignes.create!(creator: @moi, body: "La synthèse : (#{DOC})")
      perform_enqueued_jobs(only: LinkPreviewJob)
      ligne
    end
    assert_empty @appels, "la page Google n'est jamais lue : privée, elle ne dirait que « Connexion »"
    apercu = ligne.reload.link_preview
    assert apercu.ready?
    assert_nil apercu.title
    assert_equal "Google Docs", apercu.site_name

    sign_in_as @moi
    post switch_hub_path(@hub)
    get messagerie_salon_path(@salon)
    assert_select "[data-testid=link-preview][data-google=document]", 1
    assert_select "[data-testid=link-preview-title][href=?]", DOC, text: "Document"
    assert_select "[data-testid=link-preview-google-icon][data-genre=document]"
    assert_select "[data-lightbox-type-param=google][data-lightbox-url-param=?]", "https://docs.google.com/document/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789abcdEf/preview"
  end

  test "un lien Google avec jeton : le nom du fichier et sa dernière modification" do
    avant = GoogleDrive.transport
    GoogleDrive.transport = DriveDouble.new
    ligne = avec_jeton_google do
      ligne = @lignes.create!(creator: @moi, body: DOC)
      perform_enqueued_jobs(only: LinkPreviewJob)
      ligne
    end
    apercu = ligne.reload.link_preview
    assert_equal "Synthèse des ateliers de design", apercu.title
    assert_equal "Modifié le 18 septembre 2026 par Eric", apercu.description

    sign_in_as @moi
    post switch_hub_path(@hub)
    get messagerie_salon_path(@salon)
    assert_select "[data-testid=link-preview-title]", text: "Synthèse des ateliers de design"
    assert_select "[data-testid=link-preview-description]", text: "Modifié le 18 septembre 2026 par Eric"
  ensure
    GoogleDrive.transport = avant
    GoogleMeet::TokenCache.reset!
  end

  test "un message à deux liens a deux cartes, dans l'ordre ; masquer les retire toutes" do
    tableur = "https://docs.google.com/spreadsheets/d/1ZyXwVuTsRqPoNmLkJiHgFeDcBa9876543210zyxWv/edit"
    ligne = sans_jeton_google do
      ligne = @lignes.create!(creator: @moi, body: "La synthèse (#{DOC}) et le parallèle (#{tableur}), et encore #{DOC}")
      perform_enqueued_jobs(only: LinkPreviewJob)
      ligne
    end
    assert_equal [ DOC, tableur ], ligne.reload.liens_externes, "sans doublon"
    assert_equal [ DOC, tableur ], ligne.apercus_visibles.map(&:url)

    sign_in_as @moi
    post switch_hub_path(@hub)
    get messagerie_salon_path(@salon)
    assert_select "#campfire_line_#{ligne.id} [data-testid=link-preview]", 2
    assert_select "#campfire_line_#{ligne.id} [data-google=tableur] [data-lightbox-type-param=google]"

    ligne.masquer_apercu!
    assert_empty ligne.reload.apercus_visibles
  end

  test "un lien ajouté en modifiant le message reçoit sa carte" do
    ligne = sans_jeton_google do
      ligne = @lignes.create!(creator: @moi, body: DOC)
      perform_enqueued_jobs(only: LinkPreviewJob)
      ligne.update!(body: "#{DOC} et https://exemple.org/jardin")
      perform_enqueued_jobs(only: LinkPreviewJob)
      ligne
    end
    assert_equal [ DOC, "https://exemple.org/jardin" ], ligne.reload.apercus_visibles.map(&:url)
  end

  test "une carte Google sans nom se retente au bout d'un jour, pas d'une semaine" do
    apercu = LinkPreview.pour(DOC)
    apercu.update!(status: "ready", fetched_at: 2.days.ago, site_name: "Google Docs")
    assert apercu.a_rafraichir?
    apercu.update!(title: "Synthèse")
    assert_not apercu.a_rafraichir?
  end

  private

  def sans_jeton_google(&) = avec_env_google(IDENTIFIANTS_GOOGLE.transform_values { nil }, &)
  def avec_jeton_google(&) = avec_env_google(IDENTIFIANTS_GOOGLE, &)

  def avec_env_google(valeurs)
    avant = valeurs.keys.index_with { |cle| ENV[cle] }
    valeurs.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
    yield
  ensure
    avant.each { |cle, valeur| valeur.nil? ? ENV.delete(cle) : ENV[cle] = valeur }
  end
end
