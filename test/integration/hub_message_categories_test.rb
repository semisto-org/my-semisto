require "test_helper"

# « Change message categories » — leur écran d'Adminland, relevé le 2026-08-02 :
# « These categories are the defaults used for new projects, but you can create
# custom categories from within each project later if desired. **Changes you make
# below won't apply to existing projects or project templates.** »
#
# Chez nous, les cinq catégories d'origine étaient une constante figée : un hub
# qui organise ses messages autrement devait les refaire projet par projet.
class HubMessageCategoriesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")
  end

  test "sans rien décider, un projet reçoit les cinq catégories d'origine" do
    projet = projet_avec_board

    assert_equal MessageCategory.coded_defaults.map { |c| c[:name] },
                 MessageCategory.where(bucket: projet).ordered.map(&:name)
  end

  test "les catégories du hub deviennent celles des prochains projets" do
    patch hub_settings_message_categories_path,
          params: { emojis: [ "🌱", "🚜", "" ], names: [ "Semis", "Chantier", "" ] }
    assert_redirected_to hub_settings_message_categories_path

    projet = projet_avec_board
    categories = MessageCategory.where(bucket: projet).ordered

    assert_equal [ "Semis", "Chantier" ], categories.map(&:name),
      "une ligne sans nom n'est pas une catégorie"
    assert_equal [ "🌱", "🚜" ], categories.map(&:emoji)
  end

  # LA règle de leur écran, et celle des noms d'outils : ce qui est décidé ici ne
  # réécrit pas ce qui existe.
  test "un projet déjà créé garde ses catégories" do
    projet = projet_avec_board
    avant = MessageCategory.where(bucket: projet).ordered.map(&:name)

    patch hub_settings_message_categories_path, params: { emojis: [ "🌱" ], names: [ "Semis" ] }

    assert_equal avant, MessageCategory.where(bucket: projet).ordered.map(&:name),
      "« Changes you make below won't apply to existing projects »"
  end

  test "l'ordre saisi est l'ordre des catégories créées" do
    patch hub_settings_message_categories_path,
          params: { emojis: [ "🅰️", "🅱️", "🆎" ], names: [ "Alpha", "Beta", "Gamma" ] }

    projet = projet_avec_board
    assert_equal [ "Alpha", "Beta", "Gamma" ], MessageCategory.where(bucket: projet).ordered.map(&:name)
  end

  test "on revient aux catégories d'origine" do
    patch hub_settings_message_categories_path, params: { emojis: [ "🌱" ], names: [ "Semis" ] }
    assert @hub.reload.custom_message_categories?

    delete hub_settings_message_categories_path
    @hub.reload

    assert_not @hub.custom_message_categories?
    assert_equal MessageCategory.coded_defaults.map { |c| c[:name] },
                 @hub.seed_message_categories.map { |c| c[:name] }
  end

  test "un emoji est facultatif, un nom ne l'est pas" do
    patch hub_settings_message_categories_path, params: { emojis: [ "", "🌱" ], names: [ "Sans emoji", "" ] }
    @hub.reload

    assert_equal [ "Sans emoji" ], @hub.seed_message_categories.map { |c| c[:name] }
    assert_nil @hub.seed_message_categories.first[:emoji]
  end

  test "aucune fuite entre hubs" do
    patch hub_settings_message_categories_path, params: { emojis: [ "🌱" ], names: [ "Semis" ] }

    # L'amorce se lit au niveau du MODÈLE : passer par l'écran demanderait de
    # basculer de hub, ce qui testerait la bascule plutôt que la règle.
    cat = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @user)
    MessageCategory.seed_defaults!(cat)

    assert_equal MessageCategory.coded_defaults.map { |c| c[:name] },
                 MessageCategory.where(bucket: cat).ordered.map(&:name),
      "les catégories d'un hub ne débordent pas sur un autre"
  end

  test "l'écran affiche les catégories courantes et sa note" do
    get hub_settings_message_categories_path
    assert_response :success

    assert_select "[data-testid=message-category-row]", MessageCategory::DEFAULTS.size
    assert_match I18n.t("ui.message_categories_note"), response.body
  end

  # Le retour aux catégories d'origine n'a de sens — et ne s'affiche — que si
  # quelque chose a été personnalisé.
  test "le retour aux catégories d'origine ne s'offre que s'il y a de quoi revenir" do
    get hub_settings_message_categories_path
    assert_select "[data-testid=message-categories-reset]", 0

    @hub.replace_message_categories!([ { name: "Semis", emoji: "🌱" } ])
    get hub_settings_message_categories_path
    assert_select "[data-testid=message-categories-reset]", 1
  end

  test "un membre ordinaire n'accède pas à l'écran" do
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    get hub_settings_message_categories_path
    assert_redirected_to root_path
  end

  test "Adminland mène à l'écran" do
    get hub_settings_root_path
    assert_select "[data-testid=hub-settings-message-categories-link]", 1
  end

  private

  # Les catégories s'amorcent à l'ouverture du board, pas à la création du projet.
  def projet_avec_board
    projet = Project.create!(hub: @hub.reload, name: "Verger #{rand(9999)}", kind: "circle", creator: @user)
    projet.project_memberships.create!(user: @user)
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    get message_board_path(board)
    projet
  end
end
