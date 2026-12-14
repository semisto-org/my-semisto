require "test_helper"

# ISC-1140→1144 (#1182) — LA CAPTURE : la modale native, le contexte, l'écran
# nommé, « ça ressemble à… » et la porte depuis la page de plantage.
#
# Le fil rouge : tout ce que la personne n'a pas eu à taper doit être JUSTE, et
# tout ce qui vient du navigateur doit être VÉRIFIÉ. Un contexte faux est pire
# qu'un contexte absent — on trierait sur une donnée inventée.
class BuilderCaptureTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.builder
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── ISC-1140 — LA MODALE ────────────────────────────────────────────────────

  test "?modal=1 rend le MÊME formulaire, dans son frame, sans en-tête de lentille" do
    get new_builder_request_path(modal: 1)
    assert_response :success

    assert_select "turbo-frame#builder_capture", 1
    assert_select "[data-testid=builder-form]", 1
    BuilderRequest::KINDS.each { |k| assert_select "[data-testid=builder-kind-#{k}]" }
    assert_select "[data-testid=builder-body-editor]", 1
    assert_select "form[enctype='multipart/form-data']", 1,
                  "sans multipart, la capture d'écran partirait dans le vide, sans erreur"

    # L'habit de la modale : ni en-tête de lentille, ni shell (le layout est
    # coupé — sans quoi la réponse porterait un SECOND frame `builder_capture`,
    # celui du lanceur, et Turbo recollerait le mauvais des deux).
    assert_select "[data-testid=builder-new-page]", 0
    assert_select "[data-testid=feedback-launcher]", 0
    assert_not_includes response.body, "<body"
  end

  test "la soumission en modale répond par le panneau de confirmation, dans le frame" do
    assert_difference -> { BuilderRequest.count }, 1 do
      post builder_requests_path(modal: 1), params: {
        builder_request: { kind: "bug", title: "Le calendrier saute une semaine",
                           body: "<div>Vu ce matin.</div>" }
      }
    end
    assert_response :success

    demande = dernier_recording
    assert_select "turbo-frame#builder_capture", 1
    assert_select "[data-testid=builder-captured]", 1
    assert_includes response.body, "Le calendrier saute une semaine"
    assert_includes response.body, "Tu seras prévenu·e à chaque avancée."
    # Les deux sorties, et leur `target=_top` : sans lui, la fiche s'afficherait
    # DANS la modale, à 30 rem de large.
    assert_select "[data-testid=builder-captured-mine][target=_top][href=?]", builder_request_path(demande)
    assert_select "[data-testid=builder-captured-all][target=_top][href=?]", builder_requests_path
  end

  test "une erreur de validation revient DANS le frame, pas sur une page d'erreur" do
    assert_no_difference -> { BuilderRequest.count } do
      post builder_requests_path(modal: 1), params: { builder_request: { kind: "idea", title: "", body: "<div>x</div>" } }
    end
    assert_response :unprocessable_content
    assert_select "turbo-frame#builder_capture", 1
    assert_select "[data-testid=builder-errors]", 1
    assert_select "[data-testid=builder-form]", 1, "le formulaire revient — on ne perd pas ce qu'on écrivait"
  end

  test "le shell dépose la route et la lentille de la page COURANTE" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "body[data-builder-route][data-builder-interface]", 1
    corps = css_select("body").first
    assert_match(/\A[a-z0-9_\/]+#[a-z_]+\z/, corps["data-builder-route"])

    get builder_root_path
    assert_equal "builder/requests#index", css_select("body").first["data-builder-route"]
    assert_equal "builder", css_select("body").first["data-builder-interface"]
  end

  # ── ISC-1141 — LE CONTEXTE ──────────────────────────────────────────────────

  test "le contexte du navigateur entre, celui du serveur aussi, et le hub d'origine est CAPTÉ" do
    post builder_requests_path(modal: 1),
         params: { builder_request: { kind: "bug", title: "Une gêne", body: "<div>bla</div>",
                                      page_url: "http://www.example.com/todos", route: "todos#index",
                                      interface: "projecto", viewport: "1440×900" } },
         headers: { "HTTP_USER_AGENT" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " \
                                         "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36" }

    demande = dernier_recording.recordable
    assert_equal "http://www.example.com/todos", demande.page_url
    assert_equal "todos#index", demande.route
    assert_equal "projecto", demande.interface
    assert_equal "1440×900", demande.viewport
    # Dénormalisé à la création : c'est ce qui permettra de filtrer par écran en
    # B3 sans recalculer 800 libellés à chaque affichage de la liste.
    assert_equal "Tâches › liste", demande.screen
    assert_equal "Chrome/140.0", demande.user_agent[/Chrome\/[\d.]+/]
    assert_equal @hub, demande.origin_hub, "le hub d'origine est un CONSTAT de triage, pas une porte"
  end

  test "une page d'un AUTRE domaine est ignorée — la fiche n'est pas un tremplin" do
    post builder_requests_path(modal: 1),
         params: { builder_request: { kind: "bug", title: "Forgée", body: "<div>x</div>",
                                      page_url: "https://exemple-malveillant.test/phishing",
                                      route: "todos#index", viewport: "pas une taille" } }
    demande = dernier_recording.recordable
    assert_nil demande.page_url, "une URL étrangère est ignorée, comme si elle n'avait pas été donnée"
    assert_nil demande.viewport, "une taille qui n'en est pas une n'entre pas en base"
  end

  test "le contexte ne se retouche plus après coup" do
    post builder_requests_path, params: {
      builder_request: { kind: "bug", title: "Notée", body: "<div>x</div>",
                         page_url: "http://www.example.com/todos", route: "todos#index", viewport: "800×600" }
    }
    demande = dernier_recording.recordable
    patch builder_request_path(demande.recording), params: {
      builder_request: { title: "Notée", page_url: "http://www.example.com/ailleurs", route: "projects#index" }
    }
    assert_equal "http://www.example.com/todos", demande.reload.page_url
    assert_equal "todos#index", demande.route
  end

  test "la fiche montre le bloc Contexte — nommé, jamais un champ vide" do
    demande = composer!(page_url: "http://www.example.com/projects/1", route: "projects#show",
                        screen: "Projets › fiche", viewport: "1440×900",
                        user_agent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 " \
                                    "(KHTML, like Gecko) Version/17.4 Safari/605.1.15",
                        origin_hub: @hub)
    get builder_request_path(demande)
    assert_response :success
    assert_select "[data-testid=builder-context]", 1
    assert_select "[data-testid=builder-context-page][href=?]", "http://www.example.com/projects/1",
                  text: "Projets › fiche"
    assert_select "[data-testid=builder-context-page][title=?]", "http://www.example.com/projects/1"
    assert_select "[data-testid=builder-context-hub]", text: @hub.name
    assert_select "[data-testid=builder-context-device]", text: "Safari sur Mac · 1440×900"
  end

  test "une demande née DANS la lentille dit « depuis le Builder », pas son propre nom" do
    demande = composer!(route: "builder/requests#new", screen: "Terranova Builder › création", origin_hub: @hub)
    get builder_request_path(demande)
    assert_select "[data-testid=builder-context]", text: /depuis le Builder/
  end

  test "une demande sans contexte (API) dit « contexte inconnu » — jamais un blanc" do
    demande = composer!
    get builder_request_path(demande)
    assert_select "[data-testid=builder-context]", text: /contexte inconnu/
  end

  # ── ISC-1143 — « ÇA RESSEMBLE À… » ──────────────────────────────────────────

  test "les demandes proches sortent par le titre ET par le corps, accents ignorés" do
    par_titre = composer!(titre: "Le calendrier saute une semaine")
    par_corps = composer!(titre: "Autre chose")
    par_corps.recordable.update!(body: "<div>Quand j'ouvre le calendrier, ça décale.</div>")
    hors_sujet = composer!(titre: "La pépinière ne charge pas")

    get similar_builder_requests_path(q: "calendrier")
    assert_response :success
    assert_select "[data-testid=builder-similar]", 1
    assert_select "[data-testid=builder-similar-row]", 2
    assert_includes response.body, par_titre.title
    assert_includes response.body, par_corps.title
    assert_not_includes response.body, hors_sujet.title

    # Accents : personne ne tape « pépinière » dans un champ de saisie rapide.
    get similar_builder_requests_path(q: "pepiniere")
    assert_select "[data-testid=builder-similar-row]", 1
    assert_includes response.body, hors_sujet.title
  end

  test "sous quatre lettres, rien ne sort — et la liste se vide" do
    composer!(titre: "Le calendrier saute une semaine")
    get similar_builder_requests_path(q: "cal")
    assert_response :success
    assert_select "[data-testid=builder-similar]", 1
    assert_select "[data-testid=builder-similar-row]", 0

    get similar_builder_requests_path(q: "")
    assert_select "[data-testid=builder-similar-row]", 0
    # Un mot court DANS une phrase ne compte pas non plus : « le » et « sur »
    # sont dans la moitié des demandes.
    get similar_builder_requests_path(q: "le sur")
    assert_select "[data-testid=builder-similar-row]", 0
  end

  test "au plus cinq, les mieux soutenues d'abord, et jamais une fusionnée" do
    7.times { |i| composer!(titre: "Le calendrier numéro #{i}") }
    soutenue = composer!(titre: "Le calendrier très demandé")
    soutenue.recordable.update!(votes_count: 12)
    fusionnee = composer!(titre: "Le calendrier absorbé")
    fusionnee.recordable.update!(status: "merged", merged_into: soutenue.recordable)

    get similar_builder_requests_path(q: "calendrier")
    assert_select "[data-testid=builder-similar-row]", 5
    assert_not_includes response.body, "Le calendrier absorbé",
                        "une fusionnée a été absorbée : c'est l'autre qui porte la discussion"
    titres = css_select("[data-testid=builder-similar-row]").map(&:text)
    assert_includes titres.first, "Le calendrier très demandé", "les plus soutenues passent devant"
  end

  # ISC-1147 (#1183) — LA PHRASE A LAISSÉ LA PLACE AU GESTE. B2 disait « ajoute
  # ton grain de sel là-bas » faute de pouvoir voter ; B3 met « Moi aussi » sur
  # chaque ligne. C'est un LIEN `data-turbo-method` et pas un bouton : le
  # fragment est rendu DANS le formulaire de dépôt, et un <form> dans un <form>
  # est défait en silence par le navigateur.
  test "chaque ligne de « ça ressemble à… » porte son « Moi aussi »" do
    # La demande est d'un AUTRE : on ne vote pas la sienne, et l'absence de
    # bouton pour l'auteur est elle-même une règle (ISC-1147).
    Recording.compose!(bucket: @projet, creator: users(:one),
                       recordable: BuilderRequest.new(kind: "bug"),
                       title: "Le calendrier saute une semaine")
    get similar_builder_requests_path(q: "calendrier")
    assert_select "[data-testid=builder-similar]", text: /Si c'est la même chose, dis « Moi aussi »/
    assert_select "[data-testid=builder-similar-row] a[target=_top]", 1
    assert_select "[data-testid=builder-similar-vote][data-turbo-method=post]", 1
  end

  test "le formulaire porte le champ de suggestions, en modale comme dans la lentille" do
    [ new_builder_request_path, new_builder_request_path(modal: 1) ].each do |chemin|
      get chemin
      assert_response :success
      assert_select "[data-testid=builder-title][data-builder-similar-target=input]", 1, chemin
      assert_select "[data-builder-similar-target=results]", 1, chemin
      assert_select "[data-testid=builder-form][data-builder-similar-url-value=?]",
                    similar_builder_requests_path, 1, chemin
    end
  end

  test "l'édition ne propose ni suggestions ni champs de contexte" do
    demande = composer!(titre: "La mienne")
    demande.update!(creator: @user)
    get edit_builder_request_path(demande)
    assert_response :success
    assert_select "[data-builder-similar-target=results]", 0
    assert_select "[data-builder-context-target=pageUrl]", 0
  end

  # ── ISC-1144 — LA PAGE DE PLANTAGE ──────────────────────────────────────────

  test "new?kind=bug&page=… pré-remplit le type et NOMME la page concernée" do
    get new_builder_request_path(kind: "bug", page: "http://www.example.com/projects/1")
    assert_response :success
    assert_select "[data-testid=builder-kind-bug][checked]", 1
    assert_select "[data-testid=builder-concerned-page]", text: /Page concernée : Projets › fiche/
  end

  test "un type inventé retombe sur « bug », une page étrangère est ignorée" do
    get new_builder_request_path(kind: "licorne", page: "https://exemple-malveillant.test/phishing")
    assert_response :success
    assert_select "[data-testid=builder-kind-bug][checked]", 1
    assert_select "[data-testid=builder-concerned-page]", 0
    assert_not_includes response.body, "exemple-malveillant.test"
  end

  test "les pages statiques de plantage mènent au Builder" do
    %w[500 422].each do |code|
      page = File.read(Rails.root.join("public/#{code}.html"))
      assert_includes page, "Signaler ce plantage", "public/#{code}.html"
      assert_includes page, "/builder/requests/new?kind=bug", "public/#{code}.html"
      assert_includes page, "encodeURIComponent(document.referrer || location.href)", "public/#{code}.html"
    end
  end

  # ── L'ISOLATION, PAR CE CHEMIN-LÀ ───────────────────────────────────────────

  test "la modale d'un autre hub ne rend visible AUCUN autre recording de ce hub" do
    catalan = User.create!(email_address: "cat-capture@example.com", password: "password", first_name: "Nuria")
    Membership.create!(user: catalan, hub: hubs(:catalunya), role: "member")
    wallon = composer!(titre: "Depuis la Wallonie", origin_hub: @hub)
    # Un recording ORDINAIRE du hub wallon, dont le titre ressemble à ce qu'on
    # va chercher : si la suggestion fuyait hors du projet builder, il sortirait.
    projet_wallon = Project.create!(hub: @hub, name: "Le calendrier du jardin", kind: "circle",
                                    access: "all_access", creator: @user)
    message_wallon = projet_wallon.install_tool!(kind: "message_board", name: "Le calendrier partagé",
                                                 creator: @user).root_recording

    sign_in_as catalan
    post switch_hub_path(hubs(:catalunya))

    # (a) la demande, elle, se voit de partout : c'est la décision D1, et c'est
    #     ce que ce chemin doit continuer de faire.
    get builder_request_path(wallon)
    assert_response :success

    # (b) mais RIEN d'autre du hub wallon ne passe par cette porte. Une demande
    #     déposée depuis Catalunya naît dans le projet builder — pas dans un
    #     projet wallon —, et son `origin_hub` est un constat, pas un laissez-passer.
    post builder_requests_path(modal: 1), params: {
      builder_request: { kind: "bug", title: "Vue de Catalunya", body: "<div>x</div>", route: "todos#index" }
    }
    nouvelle = dernier_recording
    assert_equal Project.builder.id, nouvelle.bucket_id
    assert_equal hubs(:catalunya), nouvelle.recordable.origin_hub

    # Et la suggestion ne fuit rien non plus : elle ne cherche que dans le
    # projet builder, pas dans les recordings du hub d'en face.
    assert_not_includes response.body, wallon.title,
                        "la réponse de dépôt ne recrache pas les demandes d'à côté"
    get similar_builder_requests_path(q: "calendrier")
    assert_response :success
    assert_not_includes response.body, projet_wallon.name,
                        "la suggestion ne sort jamais du projet builder"
    assert_not_includes response.body, message_wallon.title
  end

  private

  def dernier_recording = Recording.where(recordable_type: "BuilderRequest").order(:id).last

  def composer!(titre: "Une demande", kind: "bug", **contexte)
    Recording.compose!(bucket: @projet, creator: @user,
                       recordable: BuilderRequest.new(kind: kind, **contexte), title: titre)
  end
end
