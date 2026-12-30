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
    offenders = []
    Dir.glob(Rails.root.join("config/locales/*.yml")).sort.each do |file|
      next if File.basename(file) == "en.yml"
      tree = YAML.load_file(file, aliases: true)
      parcourir(tree, []) do |path, value|
        remainder = NOMS_PROPRES.reduce(value) { |text, name| text.gsub(name, "") }
        next unless remainder.match?(ESPERLUETTE)
        offenders << "#{File.basename(file)} — #{path.join(".")} : « #{value[0, 90]} »"
      end
    end

    assert_empty offenders, <<~MSG
      #{offenders.size} libellé(s) FR portent un « & » : écrire « et » (ou reformuler).
      Un nom propre qui le garde s'ajoute à NOMS_PROPRES.
      #{offenders.join("\n")}
    MSG
  end

  private

  def parcourir(node, path, &block)
    case node
    when Hash  then node.each { |k, v| parcourir(v, path + [ k.to_s ], &block) }
    when Array then node.each_with_index { |v, i| parcourir(v, path + [ i.to_s ], &block) }
    when String then block.call(path, node)
    end
  end
end
