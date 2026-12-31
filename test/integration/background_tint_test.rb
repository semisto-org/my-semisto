require "test_helper"

# #894 — la teinte de fond personnelle.
#
# Le test central est celui de l'ISOLATION : deux comptes, deux teintes, et
# chacun voit la sienne. Un test mono-utilisateur ne prouverait pas la partie qui
# compte — il passerait tout aussi bien sur une préférence stockée dans le hub,
# c'est-à-dire sur exactement le défaut que l'issue interdit.
class BackgroundTintTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @michael = users(:one)
    @other_one = users(:two)
    [ @michael, @other_one ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def body_background
    body = css_select("body").first
    body["style"].to_s[/background-color:\s*([^;"]+)/, 1]&.strip
  end

  # ── Ce que la fonction fait ────────────────────────────────────────────────

  test "choisir une teinte la pose sur le fond du body, et sur rien d'autre" do
    enter @michael
    patch background_tint_account_path, params: { background_tint: "mousse" }

    get projects_path(ancienne: 1)
    assert_response :success
    assert_equal User::BACKGROUND_TINTS["mousse"], body_background

    # « et sur rien d'autre » : aucun autre élément de la page ne reçoit la
    # teinte. C'est le périmètre que Michael pose lui-même — « on va commencer
    # par le body » — et c'est le genre de limite qu'une implémentation zélée
    # franchit sans qu'on s'en aperçoive.
    # La goutte elle-même rend la couleur sur sa pastille — c'est son travail, et
    # elle est donc exclue. Partout AILLEURS, la teinte ne doit apparaître nulle
    # part : c'est le périmètre que Michael pose lui-même (« on va commencer par
    # le body »), et c'est le genre de limite qu'une implémentation zélée
    # franchit sans qu'on s'en aperçoive.
    elsewhere = css_select("[style*='#{User::BACKGROUND_TINTS["mousse"]}']")
                 .reject { |n| n.ancestors("[data-testid=tint-picker]").any? }
                 .map(&:name)

    assert_equal [ "body" ], elsewhere.uniq,
      "la teinte déborde du body : #{elsewhere.uniq.join(', ')}"
  end

  test "sans teinte choisie, le body ne porte aucun fond en ligne" do
    enter @michael
    get projects_path(ancienne: 1)

    assert_nil body_background, "un fond est posé alors qu'aucune teinte n'est choisie"
  end

  # ── LE test : l'isolation entre personnes ──────────────────────────────────

  test "deux personnes du même hub voient chacune la sienne" do
    enter @michael
    patch background_tint_account_path, params: { background_tint: "prune" }
    get projects_path(ancienne: 1)
    assert_equal User::BACKGROUND_TINTS["prune"], body_background

    enter @other_one
    get projects_path(ancienne: 1)
    assert_nil body_background, "la teinte de l'un a fui chez l'autre"

    patch background_tint_account_path, params: { background_tint: "lin" }
    get projects_path(ancienne: 1)
    assert_equal User::BACKGROUND_TINTS["lin"], body_background

    # …et le premier n'a pas bougé.
    enter @michael
    get projects_path(ancienne: 1)
    assert_equal User::BACKGROUND_TINTS["prune"], body_background
  end

  test "la teinte suit la personne d'un hub à l'autre — elle appartient au compte" do
    other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @michael, hub: other_hub) { |m| m.role = "member" }

    enter @michael
    patch background_tint_account_path, params: { background_tint: "ciel" }

    post switch_hub_path(other_hub)
    get projects_path(ancienne: 1)
    assert_equal User::BACKGROUND_TINTS["ciel"], body_background
  end

  # ── La persistance ─────────────────────────────────────────────────────────

  test "le choix persiste : il est écrit sur l'utilisateur, pas dans la session" do
    enter @michael
    patch background_tint_account_path, params: { background_tint: "argile" }

    assert_equal "argile", @michael.reload.background_tint

    # Une nouvelle session — c'est ce que « d'un appareil à l'autre » veut dire
    # côté serveur : rien de la session précédente n'est réutilisé.
    reset!
    enter @michael
    get projects_path(ancienne: 1)
    assert_equal User::BACKGROUND_TINTS["argile"], body_background
  end

  # ── Le retour au défaut ────────────────────────────────────────────────────

  test "on peut revenir au fond par défaut" do
    enter @michael
    patch background_tint_account_path, params: { background_tint: "bruyere" }
    assert_equal "bruyere", @michael.reload.background_tint

    patch background_tint_account_path, params: { background_tint: "" }
    assert_nil @michael.reload.background_tint

    get projects_path(ancienne: 1)
    assert_nil body_background
  end

  # ── LA GARDE : la palette est fermée AU SERVEUR ────────────────────────────

  test "une couleur hors palette est refusée par le serveur, pas seulement absente de la vue" do
    enter @michael
    @michael.update!(background_tint: "mousse")

    [ "#000000", "red", "javascript:alert(1)", "chartreuse", "brume; color: red" ].each do |bricolage|
      patch background_tint_account_path, params: { background_tint: bricolage }
      assert_equal "mousse", @michael.reload.background_tint,
        "« #{bricolage} » a été accepté : la palette fermée n'est qu'une suggestion"
    end
  end

  # Le refus RÉPOND. Le layout principal ne rend aucun flash — un `flash[:alert]`
  # ici serait un refus muet, le défaut exact que #883 a coûté à ce projet.
  test "le refus se voit — il ne disparaît pas en silence" do
    enter @michael
    patch background_tint_account_path, params: { background_tint: "#000000" },
          headers: { "HTTP_REFERER" => projects_url }

    assert_response :unprocessable_entity
    assert_match I18n.t("flash.account.background_tint_refused"), response.body
  end

  # Le filet du filet : si un jour le layout principal se met à rendre les
  # flashs, ce test rappellera de rebasculer le refus sur un `alert` — parce que
  # la raison écrite ci-dessus aura cessé d'être vraie.
  #
  # #1274 — LA SONDE SUIT LE MARKUP. Le bloc de messages du shell a été extrait du
  # layout vers `shared/_shell_messages` pour avoir une ADRESSE (ISC-1353 : « Chut… »
  # répond en `turbo_stream` et doit pouvoir y poser sa phrase). Une sonde qui ne
  # lisait que le layout serait devenue verte pour une mauvaise raison — elle
  # regarderait un fichier où le sujet n'habite plus. Elle lit donc les deux.
  test "le layout principal ne rend toujours aucun flash" do
    [ "app/views/layouts/application.html.erb", "app/views/shared/_shell_messages.html.erb" ].each do |path|
      assert_no_match(/flash/, Rails.root.join(path).read,
        "#{path} rend désormais les flashs : le refus de teinte peut redevenir un alert")
    end
  end

  # ── L'impression ───────────────────────────────────────────────────────────

  # La feuille d'impression force `body { background: #fff !important }`. Une
  # déclaration `!important` d'auteur bat un style en ligne ORDINAIRE — c'est la
  # règle du cascade, et c'est ce qui fait que la teinte ne part pas à
  # l'imprimante sans qu'on ait rien à écrire de plus. On vérifie donc que la
  # règle est bien là, et que le style posé n'est PAS `!important` (auquel cas il
  # gagnerait, et la teinte partirait).
  test "la teinte ne part pas à l'impression" do
    sheet = Rails.root.join("app/assets/tailwind/application.css").read
    printing = sheet[/@media print\b.*/m]

    assert printing&.match?(/html,\s*body\s*\{[^}]*background:\s*#fff\s*!important/m),
      "la feuille d'impression ne neutralise plus le fond du body"

    enter @michael
    patch background_tint_account_path, params: { background_tint: "pierre" }
    get projects_path(ancienne: 1)
    assert_no_match(/background-color:[^;"]*!important/, css_select("body").first["style"].to_s,
      "le style en ligne est !important : il battrait la feuille d'impression")
  end

  # ── La commande, à sa place ────────────────────────────────────────────────

  test "la goutte est sur l'accueil, avec toute la palette et le retour au défaut" do
    enter @michael
    get projects_path(ancienne: 1)

    assert_select "[data-testid=tint-toggle]", 1
    User::BACKGROUND_TINTS.each_key do |key|
      assert_select "[data-testid=tint-swatch-#{key}]", 1, "pastille « #{key} » absente"
    end
    assert_select "[data-testid=tint-reset]", 1
  end

  test "la pastille active se signale" do
    enter @michael
    patch background_tint_account_path, params: { background_tint: "prune" }
    get projects_path(ancienne: 1)

    assert_select "[data-testid=tint-swatch-prune][aria-pressed=true]", 1
    assert_select "[data-testid=tint-swatch-lin][aria-pressed=false]", 1
  end

  # ── Ce que la teinte ne doit PAS altérer ───────────────────────────────────

  test "les couleurs porteuses de sens gardent les leurs" do
    project = @hub.projects.create!(name: "Verger d'Yvoir", kind: "circle", creator: @michael,
                                   access: "all_access",
                                   pole: @hub.poles.create!(canonical_key: "design_lab", label: "Design Lab"))

    enter @michael
    get projects_path(ancienne: 1)
    before = css_select("[data-testid=project-card-#{project.id}]").to_s

    patch background_tint_account_path, params: { background_tint: "bruyere" }
    get projects_path(ancienne: 1)
    after = css_select("[data-testid=project-card-#{project.id}]").to_s

    assert_equal before, after,
      "la teinte a modifié la carte du projet — pastille de pôle, état ou badge"
  end
end
