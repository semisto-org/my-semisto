require "test_helper"

# Les raccourcis M et F de Basecamp, relevés le 2026-08-01 sur chacun de leurs
# écrans de liste : « New list M », « Add a card M », « Start a new doc M »,
# « Filter… F ».
#
# Le contrôleur clavier ne sait rien des outils : il cherche `[data-shortcut=new]`
# et `[data-shortcut=filter]`, et c'est l'ÉCRAN qui déclare ses cibles. Une touche
# qui ne trouve rien ne fait rien — donc un écran qui oublie de se déclarer perd
# le raccourci en silence. D'où cette probe, qui ouvre chaque écran de liste et
# vérifie qu'il porte ses deux cibles.
class KeyboardTargetsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  # Chaque écran de liste : l'outil, et ce qu'on attend de lui.
  SCREENS = {
    "todoset" => { path: :todoset_path, new: true, filter: true },
    "message_board" => { path: :message_board_path, new: true, filter: true },
    "vault" => { path: :vault_path, new: true, filter: true },
    "card_table" => { path: :card_table_path, new: true, filter: true }
  }.freeze

  test "chaque écran de liste déclare ses cibles M et F" do
    SCREENS.each do |kind, expected|
      recording = @project.install_tool!(kind: kind, name: kind.titleize, creator: @user).root_recording

      get send(expected[:path], recording, ancienne: 1)
      assert_response :success, "#{kind} : l'écran doit s'ouvrir"

      assert_select "[data-shortcut=new]", 1,
        "#{kind} : la cible du raccourci M manque — la touche ne ferait rien, en silence"
      assert_select "[data-shortcut=filter]", 1,
        "#{kind} : la cible du raccourci F manque"
    end
  end

  # Un raccourci que personne ne peut découvrir n'existe pas : le panneau d'aide
  # doit les nommer.
  test "le panneau d'aide documente M et F" do
    get root_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=kbd-help]" do
      assert_select "kbd", text: "M"
      assert_select "kbd", text: "F"
    end
    assert_match I18n.t("ui.kbd_new"), response.body
    assert_match I18n.t("ui.kbd_filter"), response.body
  end
end
