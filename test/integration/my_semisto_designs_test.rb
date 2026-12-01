require "test_helper"

# 7b.4-V1.x T4 (ISC-518/519, D8) — « Mon jardin » : la page du porteur dans My
# Semisto. Ce que ce banc prouve : la règle d'accès (porteur = contact rattaché
# au membre) tient dans les deux sens — celui qui porte voit, celui qui ne porte
# pas reçoit 404 — et une réponse du porteur atterrit VRAIMENT dans l'analyse de
# site du designer, signée et datée.
class MySemistoDesignsTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @member = members(:one_member)
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design",
                              creator: users(:one), access: "all_access")
    @contact = Contact.create!(hub: @hub, kind: "person", first_name: "Camille", last_name: "Dupont",
                               email: "camille@example.com", member: @member)
    ProjectHolder.create!(project: @design, contact: @contact, primary: true)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  # Le portail se connecte par lien signé — patron des autres bancs My Semisto.
  def sign_in_member(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  test "le porteur voit SON jardin, en langage clair" do
    sign_in_member
    get "/my/designs/#{@design.id}"
    assert_response :success

    assert_select "h1", text: "Jardin-forêt Dupont"
    assert_select "[data-testid=design-phase-badge]", text: "Réception"
    assert_select "[data-testid=design-phase-help]", text: /reçu ta demande/
    assert_select "[data-testid=design-questionnaire]"
    # Aucun vocabulaire INTERNE ne fuit dans la page du porteur. On lit le texte
    # rendu, pas la source : `_method=patch` et les noms d'assets ne sont pas des
    # mots de l'interface.
    texte = css_select("main").text
    # Bornes de mot : « conception » est du français, « Conceptio » est le nom
    # interne de la lentille.
    assert_no_match(/\brecordable\b|\bConceptio\b|\bpatch\b|\bbucket\b/i, texte)
  end

  # « Qui s'en occupe » s'adresse au porteur : ce sont des gens. Nova est membre
  # des projets par opt-in — sans filtre, le client lisait le nom d'un robot
  # dans la liste de celles et ceux qui s'occupent de son jardin.
  test "le porteur ne voit que des humains dans « qui s'en occupe »" do
    humaine = User.create!(full_name: "Julie Dubois", email_address: "julie.d@exemple.org",
                           password: "azerty1234", kind: "human")
    [ humaine, User.nova ].each { |u| @design.members << u unless @design.members.include?(u) }

    sign_in_member
    get "/my/designs/#{@design.id}"
    assert_select "[data-testid=design-team]", text: /Julie Dubois/
    assert_select "[data-testid=design-team]", text: /Nova/, count: 0
  end

  test "un membre qui ne porte rien ne voit ni l'entrée de nav ni la page" do
    autre = members(:two_member)
    sign_in_member(autre)

    get "/my/designs"
    assert_response :success
    assert_select "[data-testid=designs-empty]"

    get "/my/designs/#{@design.id}"
    assert_response :not_found, "un design qu'on ne porte pas n'existe pas pour ce membre"
  end

  test "retirer le porteur ferme la porte à la requête suivante" do
    sign_in_member
    get "/my/designs/#{@design.id}"
    assert_response :success

    ProjectHolder.find_by(project: @design, contact: @contact).destroy!

    get "/my/designs/#{@design.id}"
    assert_response :not_found
  end

  test "une réponse du porteur atterrit dans l'analyse de site, signée et datée" do
    sign_in_member

    assert_difference -> { SiteAnalysis.count }, 1 do
      patch "/my/designs/#{@design.id}/answer",
            params: { field: "wishlist", value: "Un cerisier et des framboises" }, as: :json
    end
    assert_response :success

    analysis = SiteAnalysis.last
    assert_equal "Un cerisier et des framboises", analysis.field("client_observations", "wishlist")
    stamp = analysis.sections[MySemisto::HolderQuestionnaire::META_KEY]["wishlist"]
    assert_equal @member.name, stamp["by"]
    assert stamp["at"].present?

    # Une seconde réponse ne crée pas une seconde analyse.
    assert_no_difference -> { SiteAnalysis.count } do
      patch "/my/designs/#{@design.id}/answer",
            params: { field: "expectations", value: "Nourrir la famille" }, as: :json
    end
    assert_equal 2, MySemisto::HolderQuestionnaire.new(analysis.reload).answered_count

    # La signature se voit sur la page.
    get "/my/designs/#{@design.id}"
    assert_select "[data-testid=design-stamp-wishlist]", text: /#{@member.name}/
  end

  # Trouvé en mesurant l'écran (2026-08-11) : les blobs décoratifs de la page de
  # connexion débordaient de 132 px et TOUT le portail se défilait latéralement,
  # dès la première page qu'un membre voit. `overflow: hidden` sur <body> ne les
  # clippait pas — il se propage au viewport. Le calque décoratif clippe désormais.
  test "l'écran de connexion clippe son décor" do
    get "/my/login"
    assert_response :success
    assert_select ".my-auth-decor .my-blob", 5,
      "les blobs doivent vivre DANS le calque qui les clippe, jamais en enfants directs du body"
    assert_select "body > .my-blob", 0
  end

  test "un champ hors questionnaire n'écrit rien" do
    sign_in_member
    patch "/my/designs/#{@design.id}/answer",
          params: { field: "prix_du_the", value: "42" }, as: :json
    assert_response :success
    assert_equal 0, SiteAnalysis.last.filled_fields
  end

  test "le designer retrouve la réponse du porteur dans son analyse de site" do
    sign_in_member
    patch "/my/designs/#{@design.id}/answer",
          params: { field: "wishlist", value: "Un cerisier" }, as: :json

    user = users(:one)
    Membership.find_or_create_by!(user: user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: user, hub: @hub, interface: "conceptio")
    sign_in_as user
    post switch_hub_path(@hub)

    get project_analysis_path(@design, section: "client_observations")
    assert_response :success
    assert_select "textarea", text: /Un cerisier/
    # ET SIGNÉE À L'ÉCRAN. Le tampon (qui, quand) était rangé en base depuis la
    # première version — `HolderQuestionnaire` le dit dans son en-tête — mais la
    # page du designer ne l'a jamais lu : il trouvait la parole de son client dans
    # un champ nu, indiscernable de son propre brouillon, et pouvait l'écraser
    # sans savoir ce qu'il effaçait.
    assert_select "[data-testid=holder-stamp-wishlist]", { count: 1 },
      "la réponse du porteur doit porter sa signature sur l'écran du designer"
    assert_select "[data-testid=holder-stamp-wishlist]", text: /Réponse du porteur/

    # Une section ordinaire n'a rien à signer : la signature appartient au porteur.
    get project_analysis_path(@design, section: "climate")
    assert_select "[data-testid^=holder-stamp-]", { count: 0 }
  end
end
