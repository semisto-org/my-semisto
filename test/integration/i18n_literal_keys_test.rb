require "test_helper"

# Une clé de traduction renommée dans le YAML mais encore nommée dans le code ne
# lève rien : la page affiche un morceau de balise à la place du libellé (l'entrée
# « Carnets » de la barre des membres, 2026-12-31). Ce test lit les clés écrites en
# toutes lettres, y compris celles qu'on passe à un objet avant de les traduire.
class I18nLiteralKeysTest < ActiveSupport::TestCase
  LITERAL = /["']([a-z_0-9]+(?:\.[a-z_0-9]+){2,})["']/

  test "every translation key written in the code has a text" do
    missing = Dir[Rails.root.join("app/**/*.{rb,erb}")].flat_map do |file|
      File.foreach(file).with_index(1).flat_map do |line, number|
        next [] if line.match?(/^\s*#/) || line.include?("default:")

        line.scan(LITERAL).flatten.select { |key| section?(key) && !I18n.exists?(key, :fr) }
            .map { |key| "#{file.delete_prefix("#{Rails.root}/")}:#{number} #{key}" }
      end
    end

    assert_empty missing, "keys without a French text:\n#{missing.join("\n")}"
  end

  private

  # A dotted string is a key when the section that would hold it exists.
  def section?(key)
    section = I18n.t(key.rpartition(".").first, locale: :fr, default: nil)
    section.is_a?(Hash)
  end
end
