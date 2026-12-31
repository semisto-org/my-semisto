require "test_helper"
require "tmpdir"

# ── #1191 — LE RAMASSAGE DES BASES DE TEST ORPHELINES ────────────────────────
#
# Ce banc ne teste pas une fonction de nommage : il CRÉE de vraies bases
# PostgreSQL, en efface le répertoire de travail de l'une, lance la passe, et
# regarde lesquelles restent. C'est le seul protocole qui prouve l'invariant dur
# (ISC-1199) — « aucune base d'un répertoire vivant n'est jamais supprimée » —
# parce que c'est le comportement de SUPPRESSION qui peut trahir, pas le calcul
# du nom.
#
# Les bases forgées ici portent un nom dérivé de répertoires temporaires
# (`tn1191…`), et la passe est bornée par un motif qui ne peut matcher qu'eux :
# un banc qui tourne sur cette machine ne doit JAMAIS pouvoir toucher les bases
# d'un autre agent, fût-ce par accident de décor.
class BasesDeTestTest < ActiveSupport::TestCase
  setup do
    # Un jeton par test : deux tests de cette classe peuvent tourner en même
    # temps dans deux workers (Rails distribue les tests un par un, pas les
    # fichiers). Sans jeton, la passe de l'un verrait — et ramasserait — les
    # bases forgées par l'autre.
    @jeton = SecureRandom.hex(4)
    @motif = "terranova_2026_test_tn1191_#{@jeton}%"
    @etat = Dir.mktmpdir("tn1191-etat")
    @env_origine = ENV.to_h.slice("TN_PURGE_BASES_ETAT", "TN_PURGE_BASES", "TN_PURGE_BASES_JOURS",
                                  "TN_PURGE_BASES_BUDGET", "CI", "TN_ESPACE_SEUIL_GO", "TN_ESPACE_CHEMIN")
    ENV["TN_PURGE_BASES_ETAT"] = @etat
    @bases_creees = []
    @dossiers = []
  end

  teardown do
    @bases_creees.each { |name| supprimer_base(name) }
    @dossiers.each { |d| FileUtils.remove_entry(d) if Dir.exist?(d) }
    FileUtils.remove_entry(@etat) if Dir.exist?(@etat)
    %w[TN_PURGE_BASES_ETAT TN_PURGE_BASES TN_PURGE_BASES_JOURS TN_PURGE_BASES_BUDGET CI
       TN_ESPACE_SEUIL_GO TN_ESPACE_CHEMIN].each do |key|
      @env_origine.key?(key) ? ENV[key] = @env_origine[key] : ENV.delete(key)
    end
  end

  # ── Le nom, et son accord avec `config/database.yml` ───────────────────────
  # Les deux calculs sont volontairement recopiés (le YAML est évalué avant
  # l'autochargement). Ce test est ce qui les empêche de diverger : il compare
  # le calcul de `BasesDeTest` au nom de la base sur laquelle CE test tourne.
  test "le nom calculé est celui que la suite utilise réellement" do
    skip "TEST_DATABASE force un nom explicite" if ENV["TEST_DATABASE"].present?

    actual = ActiveRecord::Base.connection_db_config.database
    mother = actual.sub(/_\d+\z/, "") # `…_3` en run parallélisé

    assert_equal BasesDeTest.nom_pour(Rails.root.to_s), mother,
      "le nommage de lib/bases_de_test.rb a divergé de celui de config/database.yml (#968)"
  end

  test "une base de worker appartient à sa mère et se protège avec elle" do
    protected = [ "terranova_2026_test_alpha_1234" ]
    names = %w[
      terranova_2026_test_alpha_1234
      terranova_2026_test_alpha_1234_0
      terranova_2026_test_alpha_1234_queue
      terranova_2026_test_alpha_1234_queue_2
      terranova_2026_test_beta_9999
      terranova_2026_test_beta_9999_0
    ]

    assert_equal %w[terranova_2026_test_beta_9999 terranova_2026_test_beta_9999_0],
      BasesDeTest.orphelines(noms: names, proteges: protected)
  end

  # ── ISC-1199 + ISC-1200 — LE BANC QUI COMPTE ──────────────────────────────
  test "la passe supprime l'orpheline mûre et ne touche JAMAIS celle d'un répertoire vivant" do
    live = repertoire("vivant")
    orphaned = repertoire("orphelin")

    base_live = creer_base_pour(live)
    worker_live = creer_base("#{base_live}_0")
    base_orphaned = creer_base_pour(orphaned)
    file_orphaned = creer_base("#{base_orphaned}_queue")

    # Le répertoire orphelin disparaît — exactement ce que fait
    # `git worktree remove`. Sa base, elle, reste derrière.
    FileUtils.remove_entry(orphaned)
    refute Dir.exist?(orphaned)

    # ── Côté JEUNE de la frontière : les quatre bases viennent de naître ─────
    young = passe(racines: [ live ], maintenant: Time.now)
    assert_empty young.supprimees, "une orpheline de quelques secondes a été supprimée"
    assert_equal 2, young.trop_jeunes
    [ base_live, worker_live, base_orphaned, file_orphaned ].each do |name|
      assert base_existe?(name), "#{name} a disparu alors que rien n'était mûr"
    end

    # ── Côté MÛR : on avance l'horloge de la passe au-delà de la fenêtre ─────
    mature = passe(racines: [ live ], maintenant: Time.now + 8 * 86_400)

    assert_equal [ base_orphaned, file_orphaned ].sort, mature.supprimees.sort
    refute base_existe?(base_orphaned)
    refute base_existe?(file_orphaned)

    # L'INVARIANT DUR : le répertoire vivant garde sa base ET celle de son worker.
    assert base_existe?(base_live), "la base d'un répertoire de travail VIVANT a été supprimée"
    assert base_existe?(worker_live), "la base de worker d'un répertoire VIVANT a été supprimée"

    # ISC-1204 — la trace se relit.
    journal = File.read(BasesDeTest.fichier_journal)
    assert_includes journal, base_orphaned
    assert_includes journal, "supprimée"
    refute_includes journal, "supprimée : #{base_live}"
  end

  test "un répertoire absent du dépôt courant mais connu du registre est protégé" do
    # Le cas réel : deux CLONES distincts sur la même machine. `git worktree
    # list` du clone nocturne ne mentionne pas le clone interactif — c'est le
    # registre qui rattrape, et c'est lui qu'on éprouve ici.
    other_clone = repertoire("clone")
    base = creer_base_pour(other_clone)

    BasesDeTest.enregistrer_racine(other_clone)
    assert_includes BasesDeTest.racines_du_registre, other_clone
    assert_includes BasesDeTest.racines_vivantes(racine_courante: Rails.root.to_s), other_clone

    report = passe(racines: nil, maintenant: Time.now + 30 * 86_400)

    assert_empty report.supprimees
    assert base_existe?(base), "la base d'un clone connu du registre a été supprimée"
  end

  test "un worktree voisin d'un répertoire connu est protégé sans avoir rien lancé" do
    # `~/code/terranova-2026-wt-1075` à côté de `~/code/terranova-2026` : vu
    # d'un autre clone, personne ne le connaît. Le voisinage le rattrape.
    known = repertoire("connu")
    neighbour = File.join(File.dirname(known), "tn1191-#{@jeton}-voisin")
    FileUtils.mkdir_p(File.join(neighbour, "config"))
    FileUtils.touch([ File.join(neighbour, "config", "database.yml"), File.join(neighbour, ".git") ])
    @dossiers << neighbour

    base = creer_base_pour(neighbour)
    BasesDeTest.enregistrer_racine(known)

    assert_includes BasesDeTest.racines_vivantes(racine_courante: Rails.root.to_s), neighbour

    report = passe(racines: nil, maintenant: Time.now + 30 * 86_400)

    assert_empty report.supprimees
    assert base_existe?(base), "la base d'un worktree voisin, jamais vu, a été supprimée"
  end

  test "un répertoire du registre qui a disparu ne protège plus rien" do
    gone = repertoire("disparu")
    base = creer_base_pour(gone)
    BasesDeTest.enregistrer_racine(gone)
    FileUtils.remove_entry(gone)

    refute_includes BasesDeTest.racines_vivantes(racine_courante: Rails.root.to_s), gone

    report = passe(racines: nil, maintenant: Time.now + 30 * 86_400)

    assert_includes report.supprimees, base
    refute base_existe?(base)
  end

  test "une base de worker vieille est épargnée si sa mère a servi récemment" do
    mother = "terranova_2026_test_tn1191_#{@jeton}_m"
    connection = ConnexionFactice.new(bases: {
      mother => Time.now - 3600,                 # la mère a servi il y a une heure
      "#{mother}_3" => Time.now - 30 * 86_400,   # ce worker-ci n'a pas resservi depuis
      "#{mother}_queue" => Time.now - 30 * 86_400
    })

    report = BasesDeTest::Passe.new(
      racine: Rails.root.to_s, maintenant: Time.now, connexion: connection,
      motif: @motif, racines: [], jours: 7
    ).executer

    assert_empty report.supprimees, "une famille dont la mère a servi ce matin a été ramassée"
    assert_equal 3, report.trop_jeunes
  end

  # ── ISC-1203 — LA PASSE NE FAIT JAMAIS ÉCHOUER CE À QUOI ELLE S'ACCROCHE ───
  test "un DROP refusé est noté, pas propagé" do
    connection = ConnexionFactice.new(
      bases: { "terranova_2026_test_tn1191_#{@jeton}_faux" => Time.now - 30 * 86_400 },
      erreur_au_drop: "ERROR:  database is being accessed by other users"
    )

    report = BasesDeTest::Passe.new(
      racine: Rails.root.to_s, maintenant: Time.now, connexion: connection,
      motif: @motif, racines: [], jours: 7
    ).executer

    assert_empty report.supprimees
    assert_equal 1, report.echecs.size
    assert_match(/other users/, report.echecs.first.last)
    assert_includes File.read(BasesDeTest.fichier_journal), "refusée"
  end

  test "un inventaire impossible ne supprime rien et le dit" do
    connection = ConnexionFactice.new(bases: {}, erreur_a_l_inventaire: "permission denied for function pg_stat_file")

    report = BasesDeTest::Passe.new(
      racine: Rails.root.to_s, maintenant: Time.now, connexion: connection,
      motif: @motif, racines: [], jours: 7
    ).executer

    assert_equal 0, report.examinees
    assert_empty report.supprimees
    assert_includes File.read(BasesDeTest.fichier_journal), "inventaire impossible"
  end

  test "ramasser_si_besoin avale une panne complète et rend la main" do
    ramassage_actif!
    stub_singleton(BasesDeTest, :configuration_serveur, -> { raise PG::ConnectionBad, "server closed" }) do
      assert_nothing_raised { BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s) }
    end
    assert_includes File.read(BasesDeTest.fichier_journal), "passe abandonnée"
  end

  # ── ISC-1202 — AU PLUS UNE PASSE PAR JOUR ─────────────────────────────────
  test "une seconde suite le même jour ne relance pas la passe" do
    ramassage_actif!
    past = 0
    factory = lambda do |**_options|
      Object.new.tap do |no|
        no.define_singleton_method(:executer) do
          past += 1
          nil
        end
      end
    end

    stub_singleton(BasesDeTest::Passe, :new, factory) do
      BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s)
      BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s)
      BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s)
    end

    assert_equal 1, past, "la passe a tourné plus d'une fois dans la même journée"
    assert File.exist?(BasesDeTest.fichier_passe)
  end

  test "la passe redevient due passé l'intervalle" do
    BasesDeTest.marquer_passe(Time.now - 25 * 3600)
    assert BasesDeTest.passe_due?

    BasesDeTest.marquer_passe(Time.now - 3600)
    refute BasesDeTest.passe_due?
  end

  # ── ISC-1201 — LES RÉGLAGES ────────────────────────────────────────────────
  test "TN_PURGE_BASES=0 coupe entièrement le ramassage" do
    ramassage_actif!
    ENV["TN_PURGE_BASES"] = "0"

    refute BasesDeTest.actif?
    # `capture_io` : le désarmement s'annonce désormais (#1236), et cette
    # annonce n'a pas à salir la sortie du banc — c'est le test voisin qui la
    # vérifie.
    stub_singleton(BasesDeTest::Passe, :new, ->(**_options) { flunk "la passe a tourné malgré TN_PURGE_BASES=0" }) do
      capture_io { assert_nil BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s) }
    end
    refute File.exist?(BasesDeTest.fichier_passe)
  end

  test "la fenêtre est réglable et une valeur absurde retombe sur le défaut" do
    ENV["TN_PURGE_BASES_JOURS"] = "30"
    assert_equal 30, BasesDeTest.jours_de_grace

    ENV["TN_PURGE_BASES_JOURS"] = "n'importe quoi"
    assert_equal BasesDeTest::JOURS_DEFAUT, BasesDeTest.jours_de_grace
  end

  test "le ramassage se tait dans un runner jetable (CI)" do
    ENV["CI"] = "true"
    refute BasesDeTest.actif?
  end

  # ── #1236 — UN DÉSARMEMENT SILENCIEUX EST UN DÉSARMEMENT DÉFINITIF ────────
  test "TN_PURGE_BASES=0 s'annonce à voix haute" do
    ramassage_actif!
    ENV["TN_PURGE_BASES"] = "0"

    output, _err = capture_io { BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s) }

    assert_match(/ramassage DÉSARMÉ par TN_PURGE_BASES=0/, output)
    assert_match(/agent nocturne ne doit pas le poser/, output)
  end

  test "un runner de CI se tait, lui : ce n'est le choix de personne" do
    ramassage_actif!
    ENV["CI"] = "true"

    output, _err = capture_io { BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s) }

    assert_empty output
  end

  # ── #1236 — LE GARDE-FOU D'ESPACE ────────────────────────────────────────
  test "sous le seuil, l'alerte nomme l'espace restant, le seuil et le chemin" do
    row = BasesDeTest.alerte_espace(libres: 3 * 1024**3, seuil: 10 * 1024**3, chemin: "/Volumes/Donnees")

    assert_match(/\[espace\] ALERTE/, row)
    assert_match(/3\.0 Go libres/, row)
    assert_match(/seuil 10\.0 Go/, row)
    assert_match(%r{/Volumes/Donnees}, row)
    assert_match(/PG::DiskFull/, row, "l'alerte doit nommer la panne qu'elle prévient")
    assert_match(/purge_bases_test/, row, "l'alerte doit dire quoi faire")
  end

  test "au-dessus du seuil, l'alerte se tait" do
    assert_nil BasesDeTest.alerte_espace(libres: 200 * 1024**3, seuil: 10 * 1024**3)
  end

  test "un espace illisible ne déclenche RIEN plutôt qu'une fausse alerte" do
    # Une alerte qui crie tous les jours pour rien n'est plus lue au moment où
    # elle a raison.
    #
    # `libres: nil` veut dire « mesure-le toi-même » : passé tel quel, il lisait
    # le VRAI disque, et ce test rougissait sur toute machine à moins de 10 Go
    # libres (8,8 Go dans le conteneur des agents, décembre 2026). L'illisible
    # se pose donc pour de bon : un chemin que `df` ne sait pas lire, puis une
    # mesure qui ne rend rien.
    unreadable = "/ce/chemin/n/existe/pas"
    assert_nil BasesDeTest.octets_libres(unreadable)
    assert_nil BasesDeTest.alerte_espace(chemin: unreadable, seuil: 10 * 1024**3)
    stub_singleton(BasesDeTest, :octets_libres, ->(*_args) { nil }) do
      assert_nil BasesDeTest.alerte_espace(seuil: 10 * 1024**3)
    end
  end

  test "octets_libres lit vraiment le système de fichiers" do
    free = BasesDeTest.octets_libres(Dir.home)

    assert_kind_of Integer, free
    assert_operator free, :>=, 0
  end

  test "le seuil est réglable et une valeur absurde retombe sur le défaut" do
    ENV["TN_ESPACE_SEUIL_GO"] = "25"
    assert_equal (25 * 1024**3), BasesDeTest.seuil_espace_octets

    ENV["TN_ESPACE_SEUIL_GO"] = "un tas"
    assert_equal (BasesDeTest::SEUIL_ESPACE_GO_DEFAUT * 1024**3).to_i, BasesDeTest.seuil_espace_octets
  end

  test "le garde-fou parle en première ligne quand le seuil est franchi, et le note" do
    # Seuil injecté par l'environnement : 10 Po, que ce disque ne tiendra pas.
    ENV["TN_ESPACE_SEUIL_GO"] = (10 * 1024 * 1024).to_s
    ENV["TN_ESPACE_CHEMIN"] = Dir.home

    output, _err = capture_io { BasesDeTest.alerter_si_disque_plein }

    assert_match(/\[espace\] ALERTE/, output)
    assert_match(/\[espace\] ALERTE/, File.read(BasesDeTest.fichier_journal))
  end

  test "le garde-fou ne lève jamais, même si la mesure explose" do
    stub_singleton(BasesDeTest, :octets_libres, ->(*_args) { raise Errno::ENOENT, "df" }) do
      assert_nothing_raised { assert_nil BasesDeTest.alerter_si_disque_plein }
    end
    assert_includes File.read(BasesDeTest.fichier_journal), "garde-fou d'espace muet"
  end

  # ── Outillage du banc ─────────────────────────────────────────────────────

  # Une connexion qui obéit au même contrat que `BasesDeTest::Connexion`, et
  # qui peut refuser ce qu'on lui demande — pour éprouver la robustesse sans
  # dépendre d'un accident réel de PostgreSQL.
  class ConnexionFactice
    attr_reader :drops

    def initialize(bases:, erreur_au_drop: nil, erreur_a_l_inventaire: nil)
      @bases = bases
      @erreur_au_drop = erreur_au_drop
      @erreur_a_l_inventaire = erreur_a_l_inventaire
      @drops = []
    end

    def lignes(sql)
      return [ [ "4096" ] ] if sql.include?("pg_database_size")
      raise PG::InsufficientPrivilege, @erreur_a_l_inventaire if @erreur_a_l_inventaire

      @bases.map { |name, date| [ name, date.to_f.to_s ] }
    end

    def executer(sql)
      raise PG::ObjectInUse, @erreur_au_drop if @erreur_au_drop

      @drops << sql
    end

    def echapper(value) = "'#{value}'"
    def fermer = nil
  end

  private
    # Le banc ne doit dépendre d'aucun réglage ambiant : un `TN_PURGE_BASES=0`
    # posé dans le shell de l'agent ne doit pas rendre ces tests-là verts pour
    # la mauvaise raison. (L'état est restauré en `teardown`.)
    def ramassage_actif!
      ENV.delete("CI")
      ENV.delete("TN_PURGE_BASES")
    end

    # Le budget est posé, pas hérité : ces tests disent QUELLES bases partent,
    # pas en combien de temps. Avec les 10 s par défaut, un `DROP DATABASE` (qui
    # force un checkpoint) dépassait le budget sous la charge de la suite
    # complète, et la seconde orpheline était reportée à la passe suivante :
    # le test rougissait sans que la passe ait tort.
    BUDGET_DU_BANC = 600

    def passe(racines:, maintenant:, jours: 7)
      BasesDeTest::Passe.new(
        racine: Rails.root.to_s, maintenant: maintenant, motif: @motif,
        racines: racines, jours: jours, budget: BUDGET_DU_BANC
      ).executer
    end

    def repertoire(role)
      Dir.mktmpdir("tn1191-#{@jeton}-#{role}").tap { |d| @dossiers << d }
    end

    def creer_base_pour(root) = creer_base(BasesDeTest.nom_pour(root))

    def creer_base(name)
      administrer { |c| c.executer(%(CREATE DATABASE "#{name}" TEMPLATE template0)) }
      @bases_creees << name
      name
    end

    def supprimer_base(name)
      # `DROP … IF EXISTS` sur une base déjà partie fait crier un NOTICE au
      # serveur, qui atterrit dans la sortie du banc. On regarde d'abord.
      return unless base_existe?(name)

      administrer { |c| c.executer(%(DROP DATABASE IF EXISTS "#{name}")) }
    rescue StandardError
      nil
    end

    def base_existe?(name)
      administrer do |c|
        c.lignes("select 1 from pg_database where datname = #{c.echapper(name)}").any?
      end
    end

    def administrer
      connection = BasesDeTest::Connexion.ouvrir(BasesDeTest.configuration_serveur)
      yield connection
    ensure
      connection&.fermer
    end
end
