require "test_helper"

# #1025 — LA BASCULE PAR HUB, au modèle.
#
# La doctrine du 2026-08-03 (`Tool::HIDDEN_KINDS` / `UNINSTALLABLE_KINDS`) dit
# deux choses : masquer là où l'outil est installé, et fermer la porte d'entrée.
# Un hub qui éteint un type vaut LES DEUX À LA FOIS — et rien n'est détruit.
class HubToolToggleTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other_one = hubs(:catalunya)
  end

  test "un hub neuf n'a aucun outil désactivé" do
    assert_equal [], Hub.new(name: "Neuf").disabled_tools,
      "la bascule est livrée vide : aucun outil ne s'éteint au réveil"
  end

  # LE test qui garde la décision de Michael : cette issue livre la bascule, pas
  # le geste. `card_table` (« Cartes ») reste actif partout à la livraison.
  test "card_table est actif par défaut dans tous les hubs" do
    Hub.find_each do |hub|
      assert_not hub.tool_disabled?("card_table"),
        "aucun hub ne doit naître avec les Cartes éteintes — le clic appartient à Michael"
    end
  end

  test "désactiver puis réactiver est idempotent" do
    @hub.disable_tool!("card_table")
    @hub.disable_tool!("card_table")
    assert_equal [ "card_table" ], @hub.reload.disabled_tools, "pas de doublon dans la liste"

    @hub.enable_tool!("card_table")
    @hub.enable_tool!("card_table")
    assert_equal [], @hub.reload.disabled_tools
  end

  test "un type d'outil inconnu est refusé" do
    assert_raises(ArgumentError) { @hub.disable_tool!("licorne") }
    assert_raises(ArgumentError) { @hub.enable_tool!("licorne") }
  end

  # Les types posés à la demande par un outil métier n'ont pas de bascule à
  # l'écran ; le modèle refuse aussi de leur en écrire une par un POST forgé.
  test "un type non basculable est refusé" do
    Tool::UNINSTALLABLE_KINDS.each do |kind|
      assert_raises(ArgumentError, "#{kind} ne doit pas pouvoir être éteint") { @hub.disable_tool!(kind) }
    end
    assert_equal [], @hub.reload.disabled_tools
  end

  test "la bascule d'un hub ne touche aucun autre hub" do
    @hub.disable_tool!("card_table")

    assert @hub.reload.tool_disabled?("card_table")
    assert_not @other_one.reload.tool_disabled?("card_table"), "aucune fuite inter-hubs"
    assert_includes Tool.installable_kinds_for(@other_one), "card_table"
    assert_not_includes Tool.installable_kinds_for(@hub), "card_table"
  end

  # LE POINT DE LECTURE UNIQUE. Étendre `Tool.visible` suffit : tout appelant en
  # hérite sans savoir qu'un hub a éteint quoi que ce soit.
  test "Tool.visible exclut le type éteint du hub, et de lui seul" do
    user = users(:one)
    here = Project.create!(hub: @hub, name: "Ici", kind: "circle", creator: user)
    elsewhere = Project.create!(hub: @other_one, name: "Ailleurs", kind: "circle", creator: user)
    tool_here = here.install_tool!(kind: "card_table", creator: user)
    tool_elsewhere = elsewhere.install_tool!(kind: "card_table", creator: user)

    @hub.disable_tool!("card_table")

    assert_not_includes here.tools.visible(@hub.reload), tool_here
    assert_includes elsewhere.tools.visible(@other_one), tool_elsewhere
    assert_not tool_here.shown?(@hub), "`shown?` est la même règle, à l'instance"
    assert tool_elsewhere.shown?(@other_one)
  end

  # Le masquage PRODUIT reste au-dessus du réglage de hub : un type non
  # installable le reste, quoi que règle le hub.
  test "les deux constantes restent la règle du produit" do
    assert_includes Tool.hidden_kinds_for(@hub), "questionnaire"
    assert_not_includes Tool.installable_kinds_for(@hub), "palette"
  end

  test "le compteur d'usage ne compte que les projets vivants" do
    user = users(:one)
    before = @hub.projects_using_tool_counts.fetch("card_table", 0)

    live = Project.create!(hub: @hub, name: "Vivant", kind: "circle", creator: user)
    live.install_tool!(kind: "card_table", creator: user)
    template = Project.create!(hub: @hub, name: "Gabarit", kind: "circle", creator: user, is_template: true)
    template.install_tool!(kind: "card_table", creator: user)
    trash = Project.create!(hub: @hub, name: "Jeté", kind: "circle", creator: user, status: "trashed")
    trash.install_tool!(kind: "card_table", creator: user)

    assert_equal before + 1, @hub.projects_using_tool_counts.fetch("card_table", 0),
      "un gabarit et un projet à la corbeille ne sont pas des projets qu'on ouvre"
  end
end
