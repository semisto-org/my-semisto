require "test_helper"

# #1025 — LA BASCULE PAR HUB, au modèle.
#
# La doctrine du 2026-08-03 (`Tool::HIDDEN_KINDS` / `UNINSTALLABLE_KINDS`) dit
# deux choses : masquer là où l'outil est installé, et fermer la porte d'entrée.
# Un hub qui éteint un type vaut LES DEUX À LA FOIS — et rien n'est détruit.
class HubToolToggleTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @autre = hubs(:catalunya)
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
    assert_not @autre.reload.tool_disabled?("card_table"), "aucune fuite inter-hubs"
    assert_includes Tool.installable_kinds_for(@autre), "card_table"
    assert_not_includes Tool.installable_kinds_for(@hub), "card_table"
  end

  # LE POINT DE LECTURE UNIQUE. Étendre `Tool.visible` suffit : tout appelant en
  # hérite sans savoir qu'un hub a éteint quoi que ce soit.
  test "Tool.visible exclut le type éteint du hub, et de lui seul" do
    user = users(:one)
    ici = Project.create!(hub: @hub, name: "Ici", kind: "circle", creator: user)
    ailleurs = Project.create!(hub: @autre, name: "Ailleurs", kind: "circle", creator: user)
    outil_ici = ici.install_tool!(kind: "card_table", creator: user)
    outil_ailleurs = ailleurs.install_tool!(kind: "card_table", creator: user)

    @hub.disable_tool!("card_table")

    assert_not_includes ici.tools.visible(@hub.reload), outil_ici
    assert_includes ailleurs.tools.visible(@autre), outil_ailleurs
    assert_not outil_ici.shown?(@hub), "`shown?` est la même règle, à l'instance"
    assert outil_ailleurs.shown?(@autre)
  end

  # Le masquage PRODUIT reste au-dessus du réglage de hub : un type non
  # installable le reste, quoi que règle le hub.
  test "les deux constantes restent la règle du produit" do
    assert_includes Tool.hidden_kinds_for(@hub), "questionnaire"
    assert_not_includes Tool.installable_kinds_for(@hub), "palette"
  end

  test "le compteur d'usage ne compte que les projets vivants" do
    user = users(:one)
    avant = @hub.projects_using_tool_counts.fetch("card_table", 0)

    vivant = Project.create!(hub: @hub, name: "Vivant", kind: "circle", creator: user)
    vivant.install_tool!(kind: "card_table", creator: user)
    gabarit = Project.create!(hub: @hub, name: "Gabarit", kind: "circle", creator: user, is_template: true)
    gabarit.install_tool!(kind: "card_table", creator: user)
    corbeille = Project.create!(hub: @hub, name: "Jeté", kind: "circle", creator: user, status: "trashed")
    corbeille.install_tool!(kind: "card_table", creator: user)

    assert_equal avant + 1, @hub.projects_using_tool_counts.fetch("card_table", 0),
      "un gabarit et un projet à la corbeille ne sont pas des projets qu'on ouvre"
  end
end
