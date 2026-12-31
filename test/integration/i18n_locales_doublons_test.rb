require "test_helper"

# #1249 — la garde contre la clé sœur. En YAML, deux clés identiques dans la
# même map ne sont PAS une erreur : la dernière gagne, silencieusement, et tout
# ce que portait la première disparaît. `config/locales/fr.yml` a vécu ainsi
# avec deux `errors:` sous le même `activerecord:` — les deux messages de
# `MeetingTranscriptSpeaker` ne se résolvaient pas du tout, sans un mot au
# démarrage ni en test.
#
# Ruby ne lève rien là-dessus (ni `YAML.load`, ni `Rails.application.config
# .i18n`). Mais `YAML.parse` rend l'ARBRE DES NŒUDS, où chaque `Psych::Nodes::
# Mapping` garde ses clés dans l'ordre du fichier, avec leur ligne : il suffit
# de descendre et de comparer. C'est ce que fait `doublons_de_cles`.
#
# Même famille d'invariants que `I18nHardcodedLintTest` : un scan qui rend
# probeable une règle que la relecture humaine rate sur un fichier de 4000
# lignes.
class I18nLocalesDoublonsTest < ActiveSupport::TestCase
  # Descend l'arbre Psych et renvoie une ligne de rapport par clé dupliquée,
  # nommant le fichier, la clé et les DEUX lignes — sans ça, la garde ne sert à
  # rien le jour où elle rougit sur un fichier de cette taille.
  def doublons_de_cles(path)
    document = YAML.parse_file(path)
    return [] if document.nil? # fichier vide

    reports = []
    visiter_mappings(document) do |mapping|
      views = {}
      mapping.children.each_slice(2) do |key, _value|
        name = key.respond_to?(:value) ? key.value : key.to_s
        row = key.start_line + 1 # Psych compte à partir de 0
        if views.key?(name)
          reports << "#{chemin_court(path)} : clé « #{name} » dupliquée dans la même map — " \
                      "l. #{views[name]} et l. #{row} (la dernière gagne, la première est perdue)"
        else
          views[name] = row
        end
      end
    end
    reports
  end

  # Les fichiers du dépôt se nomment relativement à la racine (comme
  # `I18nHardcodedLintTest`) ; un YAML de fixture hors du dépôt garde son chemin
  # absolu, qui est alors la seule façon de le désigner.
  def chemin_court(path)
    path = path.to_s
    root = "#{Rails.root}/"
    path.start_with?(root) ? path.delete_prefix(root) : path
  end

  def visiter_mappings(node, &block)
    block.call(node) if node.is_a?(Psych::Nodes::Mapping)
    node.children&.each { |child| visiter_mappings(child, &block) }
  end

  test "aucun fichier de config/locales ne porte de clé dupliquée dans une même map" do
    files = Dir.glob(Rails.root.join("config/locales/**/*.yml")).sort
    assert_operator files.size, :>=, 2, "le scan doit voir les fichiers de locales"

    reports = files.flat_map { |f| doublons_de_cles(f) }

    assert_empty reports, <<~MSG
      #{reports.size} clé(s) dupliquée(s) dans config/locales/ — YAML les avale en
      silence (la dernière gagne) et tout ce que porte la première est perdu.
      Fusionne les deux maps plutôt que de les laisser cohabiter :
      #{reports.join("\n")}
    MSG
  end

  # La contre-épreuve permanente : sur un YAML qui porte un doublon connu, la
  # garde doit rougir ET nommer fichier, clé et lignes. Une garde qu'on n'a
  # jamais vue rouge n'est pas une garde.
  test "la garde repère un doublon imbriqué et nomme le fichier, la clé et les deux lignes" do
    Tempfile.create([ "doublon", ".yml" ]) do |f|
      f.write(<<~YAML)
        fr:
          activerecord:
            errors:
              models:
                a: "premier"
            models:
              b: "humanisé"
            errors:
              models:
                c: "second"
      YAML
      f.flush

      reports = doublons_de_cles(f.path)

      assert_equal 1, reports.size, "un seul doublon attendu, obtenu : #{reports.inspect}"
      report = reports.first
      assert_includes report, f.path, "le rapport doit nommer le fichier"
      assert_includes report, "« errors »", "le rapport doit nommer la clé"
      assert_includes report, "l. 3", "le rapport doit nommer la ligne de la première occurrence"
      assert_includes report, "l. 8", "le rapport doit nommer la ligne de la seconde occurrence"
    end
  end

  # #1249 — le défaut d'origine : les deux messages de MeetingTranscriptSpeaker
  # tombaient dans le bloc `errors:` perdu. Ce test échoue si on les reperd.
  test "les messages de MeetingTranscriptSpeaker se résolvent en français" do
    base = "activerecord.errors.models.meeting_transcript_speaker.attributes.contact_id"

    assert_equal "ne peut pas être posée en même temps qu'un utilisateur.",
                 I18n.t("#{base}.une_seule_designation", locale: :fr)
    assert_equal "doit être une personne du hub qui porte la réunion.",
                 I18n.t("#{base}.hors_hub", locale: :fr)
  end

  # La fusion ne doit rien avoir perdu de l'AUTRE bloc au passage : les onze
  # modèles cohabitent sous une seule clé `errors:`.
  test "la fusion des deux blocs errors n'a perdu aucun modèle" do
    templates = I18n.t("activerecord.errors.models", locale: :fr).keys

    %i[
      meeting_transcript_speaker contact expense quote_line revenue hub patch
      phase_transition canvas_feature user
    ].each { |m| assert_includes templates, m }
    assert_includes templates, :"nursery/cart_item"
  end
end
