require "test_helper"

# T8 Réunions (ISC-815/831) — le PROTOCOLE de réponse : deux sections nommées,
# lues avec deux `split`. Le point du banc est la DÉGRADATION : un modèle qui
# oublie un marqueur a quand même fait le travail, et on ne jette pas sa copie.
class MeetingMinutesTest < ActiveSupport::TestCase
  COMPLETE = <<~R.freeze
    === COMPTE RENDU ===
    ## L'essentiel
    - Trois chiffres.

    === ACTIONS OUBLIÉES ===
    - Relancer Ciney | « on rappelle lundi »
    - Prévenir les stagiaires
  R

  test "les deux sections se lisent séparément" do
    assert_equal "## L'essentiel\n- Trois chiffres.", MeetingMinutes.parse_minutes(COMPLETE)
    oversights = MeetingMinutes.parse_omissions(COMPLETE)
    assert_equal [ "Relancer Ciney", "Prévenir les stagiaires" ], oversights.map { |o| o[:body] }
    assert_equal "« on rappelle lundi »", oversights.first[:quote]
    assert_nil oversights.last[:quote], "une ligne sans citation reste recevable"
  end

  test "sans marqueur, la réponse entière est le compte rendu — et aucun oubli n'est inventé" do
    bare = "## L'essentiel\n- Trois chiffres."
    assert_equal bare, MeetingMinutes.parse_minutes(bare)
    assert_equal [], MeetingMinutes.parse_omissions(bare)
  end

  test "« aucune », les lignes vides et les fragments trop courts sont écartés" do
    answer = "#{MeetingMinutes::OMISSIONS_MARKER}\n- aucune\n\n- ok\n-    \n- Relancer Ciney"
    assert_equal [ "Relancer Ciney" ], MeetingMinutes.parse_omissions(answer).map { |o| o[:body] }
  end

  test "un titre collé à sa liste devient quand même un vrai titre" do
    html = MeetingMinutes.to_html("## L'essentiel\n- Une puce.\n- Une autre.")
    assert_includes html, "<h2>L&#39;essentiel</h2>"
    assert_includes html, "<li>Une puce.</li>"
    refute_includes html, "##"
  end

  # La matière, réduite à ce que le prompt lui demande : son texte, si elle porte
  # un transcript, et — depuis #1169 — si un scribe a documenté les points. Un
  # double plutôt qu'une réunion complète : le sujet du banc est la DEMANDE, pas
  # le rassemblement (couvert par meeting_material_test).
  Material = Struct.new(:texte, :avec_transcript, :avec_notes_de_points) do
    def to_s = texte
    def transcript? = avec_transcript
    def point_notes? = avec_notes_de_points
  end

  test "le gabarit du hub remplace le plan par défaut dans la demande" do
    prompt = MeetingMinutes.prompt(Material.new("MATIÈRE", false, false), "## Ma structure à moi")
    assert_includes prompt, "## Ma structure à moi"
    refute_includes prompt, "L'essentiel"
    assert_includes prompt, MeetingMinutes::MINUTES_MARKER
    assert_includes prompt, MeetingMinutes::OMISSIONS_MARKER
    assert_includes prompt, "Aucune transcription", "sans T7, la demande le dit franchement"
  end

  test "avec un transcript, la demande cesse de dire qu'il n'y en a pas" do
    prompt = MeetingMinutes.prompt(Material.new("MATIÈRE", true, false), nil)
    refute_includes prompt, "Aucune transcription"
  end

  # ISC-1068 (#1169) — la consigne « suis l'ordre du jour » ne s'invite que
  # lorsqu'un scribe a documenté les points : sans notes de point, elle
  # mentirait à Nova sur la matière qu'elle a sous la main.
  test "la consigne « suis l'ordre du jour » suit les NOTES DE POINT, pas le hasard" do
    with = MeetingMinutes.prompt(Material.new("MATIÈRE", false, true), nil)
    assert_includes with, "POINT PAR POINT"
    assert_includes with, "Suis l'ordre du jour"

    without = MeetingMinutes.prompt(Material.new("MATIÈRE", false, false), nil)
    refute_includes without, "POINT PAR POINT"
  end

  # ── LE RÉSUMÉ NARRATIF (ISC-1091, #1173) ───────────────────────────────────

  test "ISC-1091 — la demande porte les TROIS sections, résumé compris" do
    prompt = MeetingMinutes.prompt(Material.new("MATIÈRE", false), nil)
    assert_includes prompt, MeetingMinutes::SUMMARY_MARKER
    assert_includes prompt, "UN OU DEUX PARAGRAPHES"
    assert_includes prompt, "#{MeetingMinutes::MIN_SUMMARY} à #{MeetingMinutes::MAX_SUMMARY} caractères"
  end

  test "ISC-1091 — le résumé se lit entre ses deux marqueurs, et ne fuit nulle part" do
    reply = <<~REPLY
      === COMPTE RENDU ===
      ## L'essentiel
      - Le cursus tient sa promesse.

      === RÉSUMÉ ===
      La réunion a fait le point sur le cursus.

      Le déménagement de la pépinière reste à caler.

      === ACTIONS OUBLIÉES ===
      - Relancer Ciney | « on rappelle lundi »
    REPLY

    summary = MeetingMinutes.parse_summary(reply)
    assert_equal "La réunion a fait le point sur le cursus.\n\nLe déménagement de la pépinière reste à caler.",
                 summary
    refute_includes MeetingMinutes.parse_minutes(reply), "fait le point sur le cursus"
    assert_includes MeetingMinutes.parse_minutes(reply), "Le cursus tient sa promesse"
    assert_equal 1, MeetingMinutes.parse_omissions(reply).size
  end

  test "ISC-1091 — sans marqueur de résumé, on ne prend PAS la réponse entière" do
    reply = "=== COMPTE RENDU ===\n## L'essentiel\n- Tout va bien.\n"
    assert_equal "", MeetingMinutes.parse_summary(reply),
                 "un « résumé » qui serait le compte rendu complet remplirait l'encart de ce qu'il évite"
  end

  test "ISC-1091 — le markdown de tête est raboté : ce champ se lit en TEXTE" do
    reply = "=== RÉSUMÉ ===\n## Un titre parasite\n- une puce parasite\nDu texte suivi."
    summary = MeetingMinutes.parse_summary(reply)

    refute_includes summary, "##"
    refute_match(/^- /, summary)
    assert_includes summary, "Du texte suivi."
  end

  test "ISC-1091 — un résumé trop long est borné, jamais au milieu d'un mot" do
    reply = "=== RÉSUMÉ ===\n#{'Le cursus tient sa promesse. ' * 80}"
    summary = MeetingMinutes.parse_summary(reply)

    assert_operator summary.length, :<=, MeetingMinutes::MAX_SUMMARY
  end

  test "ISC-1091 — « Regénérer le résumé » demande UN résumé, et ne parle que du compte rendu" do
    prompt = MeetingMinutes.summary_prompt("Compte rendu écrit à la main par Maëlle.")

    assert_includes prompt, "Compte rendu écrit à la main par Maëlle."
    assert_includes prompt, MeetingMinutes::SUMMARY_MARKER
    refute_includes prompt, MeetingMinutes::MINUTES_MARKER, "ce chemin ne touche JAMAIS au compte rendu"
    refute_includes prompt, MeetingMinutes::OMISSIONS_MARKER
  end
end
