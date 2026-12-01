require "test_helper"

# Michael (2026-10-28) — pas de « & » dans les libellés de menus ni les titres
# de pages, sauf dans un nom propre : « Compte et réglages », pas « Compte &
# réglages ». La règle se vérifie sur toutes les valeurs FR : un libellé ne sait
# pas d'avance s'il finira dans un menu, un onglet ou un titre.
class LibellesSansEsperluetteTest < ActiveSupport::TestCase
  # Les noms propres, seuls à garder leur « & ».
  NOMS_PROPRES = [ "Bee & My Semisto" ].freeze
  ESPERLUETTE = /\s&(amp;)?\s/

  test "aucune valeur de locale FR ne relie deux mots par « & »" do
    coupables = []
    Dir.glob(Rails.root.join("config/locales/*.yml")).sort.each do |fichier|
      next if File.basename(fichier) == "en.yml"
      arbre = YAML.load_file(fichier, aliases: true)
      parcourir(arbre, []) do |chemin, valeur|
        reste = NOMS_PROPRES.reduce(valeur) { |texte, nom| texte.gsub(nom, "") }
        next unless reste.match?(ESPERLUETTE)
        coupables << "#{File.basename(fichier)} — #{chemin.join(".")} : « #{valeur[0, 90]} »"
      end
    end

    assert_empty coupables, <<~MSG
      #{coupables.size} libellé(s) FR portent un « & » : écrire « et » (ou reformuler).
      Un nom propre qui le garde s'ajoute à NOMS_PROPRES.
      #{coupables.join("\n")}
    MSG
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
