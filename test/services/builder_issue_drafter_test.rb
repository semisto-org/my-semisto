require "test_helper"

# ISC-1174 (#1186) — LA RÉDACTION : LE PROMPT, LES OUTILS BORNÉS, LA PORTE.
#
# Nova et GitHub sont bouchonnés de bout en bout : aucun paquet ne part d'ici.
class BuilderIssueDrafterTest < ActiveSupport::TestCase
  include BuilderGithubTestHelper

  setup do
    @auteur = users(:one)
    @projet = Project.builder
    Hub.product!
    NovaBuilderVoice.ensure_skill!
  end

  # ── La porte de complétude ─────────────────────────────────────────────────

  ISSUE_COMPLETE = <<~MD.freeze
    ## Contexte / problème
    Le calendrier saute une semaine. « Je ne vois pas la semaine 34 », dit Marie.

    ## Critères d'acceptation
    - [ ] La semaine 34 s'affiche sur mobile.
    - [ ] Un test le prouve.

    ## Périmètre (in / out)
    **In :** l'affichage. **Out :** la synchronisation.

    ## Zones de code concernées
    `app/views/calendario/weeks/_week.html.erb`

    ## Stratégie de test
    Un banc système à 390 px.

    ## Definition of Done
    Suite verte, libellés FR.
  MD

  test "la porte accepte les six sections avec une case à cocher" do
    drafter = BuilderIssueDrafter.new(demande_simple.recordable)
    assert_empty drafter.sections_manquantes(ISSUE_COMPLETE)
  end

  # Les intitulés sont cherchés SANS ACCENT et SANS CASSE : refuser une issue
  # parce qu'un modèle a écrit « CRITERES D'ACCEPTATION » aurait été une porte
  # qui joue contre son camp.
  test "la porte ignore les accents et la casse" do
    drafter = BuilderIssueDrafter.new(demande_simple.recordable)
    sans_accents = ISSUE_COMPLETE.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").upcase
    assert_empty drafter.sections_manquantes(sans_accents)
  end

  test "la porte NOMME ce qui manque, section par section" do
    drafter = BuilderIssueDrafter.new(demande_simple.recordable)
    manquantes = drafter.sections_manquantes("## Contexte / problème\nUn texte sans rien d'autre.")

    assert_includes manquantes, "Critères d'acceptation"
    assert_includes manquantes, "Definition of Done"
    assert_includes manquantes, "au moins une case « - [ ] »"
    refute_includes manquantes, "Contexte / problème"
  end

  test "six sections SANS case à cocher ne passent pas" do
    sans_case = ISSUE_COMPLETE.gsub(/^- \[ \].*$/, "Un critère en prose.")
    manquantes = BuilderIssueDrafter.new(demande_simple.recordable).sections_manquantes(sans_case)

    assert_equal [ "au moins une case « - [ ] »" ], manquantes
  end

  # ISC-1174 — le titre porte « (Builder #id) » et JAMAIS un numéro d'ISC : les
  # numéros sont réservés à la main, et une allocation automatique entrerait en
  # collision avec celle d'un humain.
  test "le titre est suffixé du numéro de la DEMANDE, jamais d'un ISC" do
    recording = demande_simple
    titre = BuilderIssueDrafter.titre_complet("Afficher la semaine 34", recording.recordable)

    assert_equal "Afficher la semaine 34 (Builder ##{recording.recordable.id})", titre
    refute_match(/ISC-\d+/, titre)
  end

  # ── Le prompt ──────────────────────────────────────────────────────────────

  test "le prompt porte la demande, le fil, les étiquettes, les notes et le CLAUDE.md" do
    recording = demande_simple(corps: "La semaine 34 n'apparaît pas sur mon téléphone.")
    demande = recording.recordable
    demande.tag!([ "Mobile" ], by: batisseur)
    demande.note_interne!("Vu aussi par Bastien.")
    recording.comment!(creator: @auteur, body: "<div>Ça le fait aussi sur ma tablette.</div>")

    captures = []
    texte = "TITRE: Afficher la semaine 34\n\n#{ISSUE_COMPLETE}"
    with_nova([ texte ], captures) do
      BuilderIssueDrafter.new(demande, client: faux_github(contents: { "CLAUDE.md" => "Toujours Hotwire." })).draft
    end

    prompt = captures.first[:prompt]
    assert_includes prompt, "La semaine 34 n'apparaît pas sur mon téléphone."
    assert_includes prompt, "Ça le fait aussi sur ma tablette."
    assert_includes prompt, "Mobile"
    assert_includes prompt, "Vu aussi par Bastien."
    assert_includes prompt, "Toujours Hotwire."
    assert_includes prompt, "Contexte / problème"
    assert_includes prompt, "JAMAIS de numéro d'ISC"
  end

  test "le modèle et ses bornes sont ceux de la rédaction" do
    captures = []
    with_nova([ "TITRE: T\n\n#{ISSUE_COMPLETE}" ], captures) do
      BuilderIssueDrafter.new(demande_simple.recordable, client: faux_github).draft
    end

    assert_equal :drafting, captures.first[:model]
    assert_equal "high", captures.first[:effort]
    assert_equal 16_000, captures.first[:max_tokens]
    assert_equal 600, captures.first[:read_timeout]
    assert_equal "drafting", captures.first[:task]
  end

  test "la ligne TITRE est retirée du corps" do
    brouillon = nil
    with_nova([ "TITRE: Afficher la semaine 34\n\n#{ISSUE_COMPLETE}" ]) do
      brouillon = BuilderIssueDrafter.new(demande_simple.recordable, client: faux_github).draft
    end

    assert_equal "Afficher la semaine 34", brouillon.title
    refute_includes brouillon.body, "TITRE:"
    assert brouillon.complete?
  end

  # Sans ligne `TITRE:`, on ne fabrique pas un titre : on garde celui de la
  # demande, qui est au moins celui que quelqu'un a écrit.
  test "sans ligne TITRE, le titre de la demande fait foi" do
    recording = demande_simple(titre: "Le calendrier saute une semaine")
    brouillon = nil
    with_nova([ ISSUE_COMPLETE ]) do
      brouillon = BuilderIssueDrafter.new(recording.recordable, client: faux_github).draft
    end

    assert_equal "Le calendrier saute une semaine", brouillon.title
  end

  # ── Les échecs ─────────────────────────────────────────────────────────────

  test "une panne de Nova est un ÉCHEC, pas une issue" do
    [ NovaBrain::PLACEHOLDER, I18n.t("nova.failure.generic"), I18n.t("nova.failure.timeout"), "" ].each do |reponse|
      brouillon = nil
      with_nova([ reponse ]) do
        brouillon = BuilderIssueDrafter.new(demande_simple.recordable, client: faux_github).draft
      end
      assert brouillon.failed?, "« #{reponse} » devrait être un échec"
      refute brouillon.complete?
    end
  end

  test "un refus du modèle est un échec nommé" do
    brouillon = nil
    with_nova([ ->(_) { raise NovaBrain::Refused, "refus deux fois" } ]) do
      brouillon = BuilderIssueDrafter.new(demande_simple.recordable, client: faux_github).draft
    end

    assert brouillon.failed?
    assert_includes brouillon.failure, "refus"
  end

  # Un dépôt injoignable ne doit PAS coûter la rédaction : l'issue sera moins
  # précise, ce qui vaut infiniment mieux que pas d'issue du tout.
  test "un CLAUDE.md illisible ne casse pas la rédaction" do
    brouillon = nil
    with_nova([ "TITRE: T\n\n#{ISSUE_COMPLETE}" ]) do
      brouillon = BuilderIssueDrafter.new(demande_simple.recordable,
                                          client: faux_github(erreur_contents: true)).draft
    end

    assert brouillon.complete?
  end

  # ── Les outils bornés ──────────────────────────────────────────────────────

  test "les outils s'arrêtent au 25e appel et répondent « budget épuisé »" do
    outils = BuilderRepoTools.new(client: faux_github(tree: [ { path: "app/models/a.rb", type: "file", size: 1 } ]))
    BuilderRepoTools::MAX_APPELS.times { outils.execute("repo_tree", { "path" => "app/models" }) }

    assert outils.budget_epuise?
    assert_equal BuilderRepoTools::BUDGET_EPUISE, outils.execute("repo_tree", { "path" => "app" })
  end

  test "les outils s'arrêtent aussi au 80 000e caractère lu" do
    gros = "x" * BuilderRepoTools::MAX_FICHIER
    outils = BuilderRepoTools.new(client: faux_github(contents: Hash.new { |h, k| h[k] = gros }))
    4.times { |i| outils.execute("repo_file", { "path" => "app/models/#{i}.rb" }) }

    assert outils.budget_epuise?, "4 × 20 000 caractères épuisent le budget"
    assert_equal BuilderRepoTools::BUDGET_EPUISE, outils.execute("repo_file", { "path" => "app/models/z.rb" })
  end

  test "un fichier trop long est TRONQUÉ, pas refusé" do
    outils = BuilderRepoTools.new(client: faux_github(contents: { "gros.rb" => "y" * 50_000 }))
    reponse = outils.execute("repo_file", { "path" => "gros.rb" })

    assert_includes reponse, "(tronqué)"
    assert_operator reponse.length, :<, 50_000
  end

  test "un fichier absent se dit, il ne lève pas" do
    outils = BuilderRepoTools.new(client: faux_github)
    assert_includes outils.execute("repo_file", { "path" => "nexiste.pas" }), "n'existe pas"
  end

  test "GitHub non configuré n'arrête pas la rédaction en cours" do
    outils = BuilderRepoTools.new(client: GithubClient.new(repo: "o/r", token: nil))
    assert_includes outils.execute("repo_search", { "q" => "x" }), "rédige avec ce que tu sais"
  end

  test "les trois outils sont offerts, avec leur schéma" do
    noms = BuilderRepoTools.new(client: faux_github).definitions.map { |d| d[:name] }
    assert_equal %w[repo_search repo_file repo_tree], noms
  end
end
