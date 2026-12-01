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
  def doublons_de_cles(chemin)
    document = YAML.parse_file(chemin)
    return [] if document.nil? # fichier vide

    rapports = []
    visiter_mappings(document) do |mapping|
      vues = {}
      mapping.children.each_slice(2) do |cle, _valeur|
        nom = cle.respond_to?(:value) ? cle.value : cle.to_s
        ligne = cle.start_line + 1 # Psych compte à partir de 0
        if vues.key?(nom)
          rapports << "#{chemin_court(chemin)} : clé « #{nom} » dupliquée dans la même map — " \
                      "l. #{vues[nom]} et l. #{ligne} (la dernière gagne, la première est perdue)"
        else
          vues[nom] = ligne
        end
      end
    end
    rapports
  end

  # Les fichiers du dépôt se nomment relativement à la racine (comme
  # `I18nHardcodedLintTest`) ; un YAML de fixture hors du dépôt garde son chemin
  # absolu, qui est alors la seule façon de le désigner.
  def chemin_court(chemin)
    chemin = chemin.to_s
    racine = "#{Rails.root}/"
    chemin.start_with?(racine) ? chemin.delete_prefix(racine) : chemin
  end

  def visiter_mappings(noeud, &bloc)
    bloc.call(noeud) if noeud.is_a?(Psych::Nodes::Mapping)
    noeud.children&.each { |enfant| visiter_mappings(enfant, &bloc) }
  end

  test "aucun fichier de config/locales ne porte de clé dupliquée dans une même map" do
    fichiers = Dir.glob(Rails.root.join("config/locales/**/*.yml")).sort
    assert_operator fichiers.size, :>=, 2, "le scan doit voir les fichiers de locales"

    rapports = fichiers.flat_map { |f| doublons_de_cles(f) }

    assert_empty rapports, <<~MSG
      #{rapports.size} clé(s) dupliquée(s) dans config/locales/ — YAML les avale en
      silence (la dernière gagne) et tout ce que porte la première est perdu.
      Fusionne les deux maps plutôt que de les laisser cohabiter :
      #{rapports.join("\n")}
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

      rapports = doublons_de_cles(f.path)

      assert_equal 1, rapports.size, "un seul doublon attendu, obtenu : #{rapports.inspect}"
      rapport = rapports.first
      assert_includes rapport, f.path, "le rapport doit nommer le fichier"
      assert_includes rapport, "« errors »", "le rapport doit nommer la clé"
      assert_includes rapport, "l. 3", "le rapport doit nommer la ligne de la première occurrence"
      assert_includes rapport, "l. 8", "le rapport doit nommer la ligne de la seconde occurrence"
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
    modeles = I18n.t("activerecord.errors.models", locale: :fr).keys

    %i[
      meeting_transcript_speaker contact expense quote_line revenue hub patch
      phase_transition canvas_feature user
    ].each { |m| assert_includes modeles, m }
    assert_includes modeles, :"nursery/cart_item"
  end

  # #1249 — l'autre doublon RÉVÉLÉ par la garde qui avait, lui, un effet visible :
  # `activity.actions.builder.reopened` était écrit DEUX FOIS sous `builder:`, et
  # la copie muette (« a rouvert », le verbe générique déjà présent un niveau
  # au-dessus) écrasait la phrase d'ISC-1161. Or `builder.reopened` figure dans
  # `ActivityHelper::SELF_CONTAINED_ACTIONS` : la phrase doit nommer la demande
  # elle-même et enchaîner sur le titre par un deux-points.
  test "la réouverture d'une demande du Builder garde sa phrase auto-portée" do
    assert_equal "a rouvert la demande :",
                 I18n.t("activity.actions.builder.reopened", locale: :fr)
    assert_includes ActivityHelper::SELF_CONTAINED_ACTIONS, "builder.reopened"
  end
end
