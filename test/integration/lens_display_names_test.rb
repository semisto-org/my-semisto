require "test_helper"

# ISC-858/859 — décision 2026-09-01 (3) : les lentilles portent des noms FRANÇAIS
# à l'écran (`projecto` → « Terranova », `administratio` → « Administratif »,
# `contacto` → « Contacts », `planto` → « Base de données végétale ») pendant que
# les CLÉS restent latines.
#
# Ce banc est le garde-fou du renommage. Sans lui, un copier-coller depuis une
# vue d'avant, une phrase ajoutée à la va-vite ou un fichier de locale repris
# d'un vieux commit remettraient « Administratio » à l'écran sans que rien ne
# proteste : le renommage est le genre de travail qui se défait tout seul.
#
# Il ne regarde QUE les valeurs affichées (le YAML est parsé, donc les
# commentaires — qui parlent d'architecture et gardent le vocabulaire latin —
# sont hors de portée par construction).
class LensDisplayNamesTest < ActiveSupport::TestCase
  ANCIENS_NOMS = /\b(?:Projecto|Administratio|Contacto|Planto|Conceptio|Academio)\b/

  # Le nom affiché de CHAQUE interface, y compris `in_situ` (un grant sans app).
  NOMS_ATTENDUS = {
    "projecto" => "Projets",
    "administratio" => "Administratif",
    "contacto" => "Contacts",
    "planto" => "Base de données végétale",
    "conceptio" => "Design Labs Dashboard",
    "academio" => "Academy",
    "nurserio" => "Nurserio",
    "builder" => "Terranova Builder",
    "network" => "Réseau",
    "in_situ" => "In Situ"
  }.freeze

  test "aucune valeur de locale FR ne porte encore un ancien nom de lentille" do
    coupables = []
    Dir.glob(Rails.root.join("config/locales/*.yml")).sort.each do |fichier|
      next if File.basename(fichier) == "en.yml" # l'API et ses descriptions restent en anglais
      arbre = YAML.load_file(fichier, aliases: true)
      parcourir(arbre, []) do |chemin, valeur|
        next unless valeur.match?(ANCIENS_NOMS)
        coupables << "#{File.basename(fichier)} — #{chemin.join(".")} : « #{valeur[0, 90]} »"
      end
    end

    assert_empty coupables, <<~MSG
      #{coupables.size} valeur(s) de locale nomment encore une lentille à l'ancienne.
      Décision 2026-09-01 (3) : la clé reste latine, le nom affiché est français —
      Terranova, Administratif, Contacts, Base de données végétale.
      #{coupables.join("\n")}
    MSG
  end

  test "chaque interface a son libellé, et c'est le nom français attendu" do
    NOMS_ATTENDUS.each do |cle, attendu|
      assert_equal attendu, I18n.t("interface.#{cle}", locale: :fr), "interface.#{cle}"
    end
  end

  # Le `default:` a disparu du contrôleur : un libellé manquant doit se voir ICI
  # plutôt que s'inventer un « Nurserio » à coups de `capitalize`.
  test "aucune interface — shell ou grant — ne se retrouve sans libellé" do
    (Interface::SHELLS + InterfaceGrant::INTERFACES).uniq.each do |cle|
      assert I18n.exists?("interface.#{cle}", :fr), "interface.#{cle} manque au bloc interface:"
    end
  end

  # Une seconde liste de noms est une seconde vérité : celle des Réglages du hub
  # a été supprimée, elle ne doit pas repousser.
  test "la liste doublon ui.interface_* n'existe plus" do
    ui = I18n.t("ui", locale: :fr)
    doublons = ui.keys.grep(/\Ainterface_/)
    assert_empty doublons, "ui.interface_* est un doublon de interface.* : #{doublons.inspect}"
  end

  private

  def parcourir(noeud, chemin, &bloc)
    case noeud
    when Hash  then noeud.each { |k, v| parcourir(v, chemin + [ k.to_s ], &bloc) }
    when Array then noeud.each_with_index { |v, i| parcourir(v, chemin + [ i.to_s ], &bloc) }
    when String then bloc.call(chemin, noeud)
    end
  end
end
