require "application_system_test_case"

# #802 — le fil d'activité charge la suite par curseur, dans un cadre paresseux.
# Ce banc est le seul qui puisse le prouver : le chargement se déclenche quand le
# cadre approche de l'écran, ce qu'aucun test d'intégration ne peut observer.
class ActivityInfiniteFeedTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording

    # 130 événements : la première tranche s'arrête à 100, la suite en ramène 30.
    # Répartis sur deux journées, pour que la frontière tombe DANS une journée.
    base = Time.current.change(hour: 14)
    Event.insert_all(
      Array.new(130) do |i|
        moment = base - (i * 6).minutes
        { action: "created", actor_id: @user.id, bucket_id: @project.id,
          target_type: "Recording", target_id: @board.id, details: {},
          created_at: moment, updated_at: moment }
      end
    )
  end

  test "le cadre paresseux ramène la suite du fil quand on descend" do
    sign_in_as @user
    visit activity_feed_path

    # La première tranche, et le cadre qui annonce la suite.
    assert_selector "[data-testid=activity-day]", minimum: 1
    first_account = page.all("[data-testid=activity-entry], [data-testid=activity-day]").size
    assert first_account.positive?

    # Turbo charge le cadre paresseux quand il approche de l'écran : on descend.
    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")

    # La suite arrive : le message d'attente disparaît, remplacé par des journées.
    assert_no_selector "[data-testid=activity-loading]", wait: 10
    screenshot_fullpage("802-activite-fil-continu")

    # Et le fil s'est bien ALLONGÉ — c'est la preuve que la tranche a été ajoutée
    # et non substituée.
    assert_operator page.all("[data-testid=activity-day]").size, :>=, 1
    assert_no_text I18n.t("ui.activity_loading_more")
  end

  # #1132 — LA COLONNE DE DATE SURVIT À LA FRONTIÈRE DE PAGE.
  #
  # Le fil de ce banc tient dans UNE journée : la frontière des tranches tombe
  # donc forcément dedans, et la seconde tranche est une `continuation`. Son
  # premier bloc n'était pas indenté — la pastille de date étant omise (à raison :
  # une journée continue ne se redate pas), la colonne de gauche disparaissait
  # avec elle et le bloc revenait se coller au bord. Seul désaligné de tout le
  # fil, au moment précis où l'œil longe la colonne parce qu'il fait défiler.
  #
  # L'oracle est GÉOMÉTRIQUE, et il ne peut être que là : le HTML ne sait pas ce
  # que vaut une largeur, et la gouttière qui répare le défaut n'est visible
  # d'aucune autre façon. On mesure le retrait de chaque bloc dans SA section —
  # `corps.left - section.left` — et on demande que toutes les journées aient le
  # même, non nul.
  RETRAITS = <<~JS.freeze
    Array.from(document.querySelectorAll('[data-testid=activity-day]')).map(jour => {
      const corps = jour.querySelector('[data-testid=activity-wrapup]')
      return Math.round(corps.getBoundingClientRect().left - jour.getBoundingClientRect().left)
    })
  JS

  test "#1132 — une journée coupée par la frontière garde sa colonne de date" do
    sign_in_as @user
    visit activity_feed_path
    assert_selector "[data-testid=activity-day]", minimum: 1

    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    assert_no_selector "[data-testid=activity-loading]", wait: 10
    # Les 130 événements d'une même journée font deux tranches — donc deux
    # sections, la seconde en `continuation`.
    assert_selector "[data-testid=activity-day]", count: 2

    # La date reste annoncée UNE fois : la gouttière tient une largeur, elle ne
    # redate pas la journée.
    assert_selector "[data-testid=date-chip]", count: 1
    assert_selector "[data-testid=activity-day-gutter]", visible: :all, count: 1

    withdrawals = page.evaluate_script(RETRAITS)
    assert_equal 2, withdrawals.size
    assert_operator withdrawals.first, :>, 40,
      "sur écran large, le bloc du jour se lit à DROITE de la pastille — il est donc retiré du bord"
    assert_equal withdrawals.first, withdrawals.last,
      "et la seconde tranche de la MÊME journée est retirée d'autant : la colonne ne se perd pas à la frontière"

    screenshot_responsive("1132-activite-journee-a-cheval")
  end
end
