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
    @bases_creees.each { |nom| supprimer_base(nom) }
    @dossiers.each { |d| FileUtils.remove_entry(d) if Dir.exist?(d) }
    FileUtils.remove_entry(@etat) if Dir.exist?(@etat)
    %w[TN_PURGE_BASES_ETAT TN_PURGE_BASES TN_PURGE_BASES_JOURS TN_PURGE_BASES_BUDGET CI
       TN_ESPACE_SEUIL_GO TN_ESPACE_CHEMIN].each do |cle|
      @env_origine.key?(cle) ? ENV[cle] = @env_origine[cle] : ENV.delete(cle)
    end
  end

  # ── Le nom, et son accord avec `config/database.yml` ───────────────────────
  # Les deux calculs sont volontairement recopiés (le YAML est évalué avant
  # l'autochargement). Ce test est ce qui les empêche de diverger : il compare
  # le calcul de `BasesDeTest` au nom de la base sur laquelle CE test tourne.
  test "le nom calculé est celui que la suite utilise réellement" do
    skip "TEST_DATABASE force un nom explicite" if ENV["TEST_DATABASE"].present?

    reelle = ActiveRecord::Base.connection_db_config.database
    mere = reelle.sub(/_\d+\z/, "") # `…_3` en run parallélisé

    assert_equal BasesDeTest.nom_pour(Rails.root.to_s), mere,
      "le nommage de lib/bases_de_test.rb a divergé de celui de config/database.yml (#968)"
  end

  test "une base de worker appartient à sa mère et se protège avec elle" do
    proteges = [ "terranova_2026_test_alpha_1234" ]
    noms = %w[
      terranova_2026_test_alpha_1234
      terranova_2026_test_alpha_1234_0
      terranova_2026_test_alpha_1234_queue
      terranova_2026_test_alpha_1234_queue_2
      terranova_2026_test_beta_9999
      terranova_2026_test_beta_9999_0
    ]

    assert_equal %w[terranova_2026_test_beta_9999 terranova_2026_test_beta_9999_0],
      BasesDeTest.orphelines(noms: noms, proteges: proteges)
  end

  # ── ISC-1199 + ISC-1200 — LE BANC QUI COMPTE ──────────────────────────────
  test "la passe supprime l'orpheline mûre et ne touche JAMAIS celle d'un répertoire vivant" do
    vivant = repertoire("vivant")
    orphelin = repertoire("orphelin")

    base_vivante = creer_base_pour(vivant)
    worker_vivant = creer_base("#{base_vivante}_0")
    base_orpheline = creer_base_pour(orphelin)
    file_orpheline = creer_base("#{base_orpheline}_queue")

    # Le répertoire orphelin disparaît — exactement ce que fait
    # `git worktree remove`. Sa base, elle, reste derrière.
    FileUtils.remove_entry(orphelin)
    refute Dir.exist?(orphelin)

    # ── Côté JEUNE de la frontière : les quatre bases viennent de naître ─────
    jeune = passe(racines: [ vivant ], maintenant: Time.now)
    assert_empty jeune.supprimees, "une orpheline de quelques secondes a été supprimée"
    assert_equal 2, jeune.trop_jeunes
    [ base_vivante, worker_vivant, base_orpheline, file_orpheline ].each do |nom|
      assert base_existe?(nom), "#{nom} a disparu alors que rien n'était mûr"
    end

    # ── Côté MÛR : on avance l'horloge de la passe au-delà de la fenêtre ─────
    mure = passe(racines: [ vivant ], maintenant: Time.now + 8 * 86_400)

    assert_equal [ base_orpheline, file_orpheline ].sort, mure.supprimees.sort
    refute base_existe?(base_orpheline)
    refute base_existe?(file_orpheline)

    # L'INVARIANT DUR : le répertoire vivant garde sa base ET celle de son worker.
    assert base_existe?(base_vivante), "la base d'un répertoire de travail VIVANT a été supprimée"
    assert base_existe?(worker_vivant), "la base de worker d'un répertoire VIVANT a été supprimée"

    # ISC-1204 — la trace se relit.
    journal = File.read(BasesDeTest.fichier_journal)
    assert_includes journal, base_orpheline
    assert_includes journal, "supprimée"
    refute_includes journal, "supprimée : #{base_vivante}"
  end

  test "un répertoire absent du dépôt courant mais connu du registre est protégé" do
    # Le cas réel : deux CLONES distincts sur la même machine. `git worktree
    # list` du clone nocturne ne mentionne pas le clone interactif — c'est le
    # registre qui rattrape, et c'est lui qu'on éprouve ici.
    autre_clone = repertoire("clone")
    base = creer_base_pour(autre_clone)

    BasesDeTest.enregistrer_racine(autre_clone)
    assert_includes BasesDeTest.racines_du_registre, autre_clone
    assert_includes BasesDeTest.racines_vivantes(racine_courante: Rails.root.to_s), autre_clone

    rapport = passe(racines: nil, maintenant: Time.now + 30 * 86_400)

    assert_empty rapport.supprimees
    assert base_existe?(base), "la base d'un clone connu du registre a été supprimée"
  end

  test "un worktree voisin d'un répertoire connu est protégé sans avoir rien lancé" do
    # `~/code/terranova-2026-wt-1075` à côté de `~/code/terranova-2026` : vu
    # d'un autre clone, personne ne le connaît. Le voisinage le rattrape.
    connu = repertoire("connu")
    voisin = File.join(File.dirname(connu), "tn1191-#{@jeton}-voisin")
    FileUtils.mkdir_p(File.join(voisin, "config"))
    FileUtils.touch([ File.join(voisin, "config", "database.yml"), File.join(voisin, ".git") ])
    @dossiers << voisin

    base = creer_base_pour(voisin)
    BasesDeTest.enregistrer_racine(connu)

    assert_includes BasesDeTest.racines_vivantes(racine_courante: Rails.root.to_s), voisin

    rapport = passe(racines: nil, maintenant: Time.now + 30 * 86_400)

    assert_empty rapport.supprimees
    assert base_existe?(base), "la base d'un worktree voisin, jamais vu, a été supprimée"
  end

  test "un répertoire du registre qui a disparu ne protège plus rien" do
    disparu = repertoire("disparu")
    base = creer_base_pour(disparu)
    BasesDeTest.enregistrer_racine(disparu)
    FileUtils.remove_entry(disparu)

    refute_includes BasesDeTest.racines_vivantes(racine_courante: Rails.root.to_s), disparu

    rapport = passe(racines: nil, maintenant: Time.now + 30 * 86_400)

    assert_includes rapport.supprimees, base
    refute base_existe?(base)
  end

  test "une base de worker vieille est épargnée si sa mère a servi récemment" do
    mere = "terranova_2026_test_tn1191_#{@jeton}_m"
    connexion = ConnexionFactice.new(bases: {
      mere => Time.now - 3600,                 # la mère a servi il y a une heure
      "#{mere}_3" => Time.now - 30 * 86_400,   # ce worker-ci n'a pas resservi depuis
      "#{mere}_queue" => Time.now - 30 * 86_400
    })

    rapport = BasesDeTest::Passe.new(
      racine: Rails.root.to_s, maintenant: Time.now, connexion: connexion,
      motif: @motif, racines: [], jours: 7
    ).executer

    assert_empty rapport.supprimees, "une famille dont la mère a servi ce matin a été ramassée"
    assert_equal 3, rapport.trop_jeunes
  end

  # ── ISC-1203 — LA PASSE NE FAIT JAMAIS ÉCHOUER CE À QUOI ELLE S'ACCROCHE ───
  test "un DROP refusé est noté, pas propagé" do
    connexion = ConnexionFactice.new(
      bases: { "terranova_2026_test_tn1191_#{@jeton}_faux" => Time.now - 30 * 86_400 },
      erreur_au_drop: "ERROR:  database is being accessed by other users"
    )

    rapport = BasesDeTest::Passe.new(
      racine: Rails.root.to_s, maintenant: Time.now, connexion: connexion,
      motif: @motif, racines: [], jours: 7
    ).executer

    assert_empty rapport.supprimees
    assert_equal 1, rapport.echecs.size
    assert_match(/other users/, rapport.echecs.first.last)
    assert_includes File.read(BasesDeTest.fichier_journal), "refusée"
  end

  test "un inventaire impossible ne supprime rien et le dit" do
    connexion = ConnexionFactice.new(bases: {}, erreur_a_l_inventaire: "permission denied for function pg_stat_file")

    rapport = BasesDeTest::Passe.new(
      racine: Rails.root.to_s, maintenant: Time.now, connexion: connexion,
      motif: @motif, racines: [], jours: 7
    ).executer

    assert_equal 0, rapport.examinees
    assert_empty rapport.supprimees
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
    passes = 0
    fabrique = lambda do |**_options|
      Object.new.tap do |faux|
        faux.define_singleton_method(:executer) do
          passes += 1
          nil
        end
      end
    end

    stub_singleton(BasesDeTest::Passe, :new, fabrique) do
      BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s)
      BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s)
      BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s)
    end

    assert_equal 1, passes, "la passe a tourné plus d'une fois dans la même journée"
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

    sortie, _err = capture_io { BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s) }

    assert_match(/ramassage DÉSARMÉ par TN_PURGE_BASES=0/, sortie)
    assert_match(/agent nocturne ne doit pas le poser/, sortie)
  end

  test "un runner de CI se tait, lui : ce n'est le choix de personne" do
    ramassage_actif!
    ENV["CI"] = "true"

    sortie, _err = capture_io { BasesDeTest.ramasser_si_besoin(racine: Rails.root.to_s) }

    assert_empty sortie
  end

  # ── #1236 — LE GARDE-FOU D'ESPACE ────────────────────────────────────────
  test "sous le seuil, l'alerte nomme l'espace restant, le seuil et le chemin" do
    ligne = BasesDeTest.alerte_espace(libres: 3 * 1024**3, seuil: 10 * 1024**3, chemin: "/Volumes/Donnees")

    assert_match(/\[espace\] ALERTE/, ligne)
    assert_match(/3\.0 Go libres/, ligne)
    assert_match(/seuil 10\.0 Go/, ligne)
    assert_match(%r{/Volumes/Donnees}, ligne)
    assert_match(/PG::DiskFull/, ligne, "l'alerte doit nommer la panne qu'elle prévient")
    assert_match(/purge_bases_test/, ligne, "l'alerte doit dire quoi faire")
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
    illisible = "/ce/chemin/n/existe/pas"
    assert_nil BasesDeTest.octets_libres(illisible)
    assert_nil BasesDeTest.alerte_espace(chemin: illisible, seuil: 10 * 1024**3)
    stub_singleton(BasesDeTest, :octets_libres, ->(*_args) { nil }) do
      assert_nil BasesDeTest.alerte_espace(seuil: 10 * 1024**3)
    end
  end

  test "octets_libres lit vraiment le système de fichiers" do
    libres = BasesDeTest.octets_libres(Dir.home)

    assert_kind_of Integer, libres
    assert_operator libres, :>=, 0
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

    sortie, _err = capture_io { BasesDeTest.alerter_si_disque_plein }

    assert_match(/\[espace\] ALERTE/, sortie)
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

      @bases.map { |nom, date| [ nom, date.to_f.to_s ] }
    end

    def executer(sql)
      raise PG::ObjectInUse, @erreur_au_drop if @erreur_au_drop

      @drops << sql
    end

    def echapper(valeur) = "'#{valeur}'"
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

    def creer_base_pour(racine) = creer_base(BasesDeTest.nom_pour(racine))

    def creer_base(nom)
      administrer { |c| c.executer(%(CREATE DATABASE "#{nom}" TEMPLATE template0)) }
      @bases_creees << nom
      nom
    end

    def supprimer_base(nom)
      # `DROP … IF EXISTS` sur une base déjà partie fait crier un NOTICE au
      # serveur, qui atterrit dans la sortie du banc. On regarde d'abord.
      return unless base_existe?(nom)

      administrer { |c| c.executer(%(DROP DATABASE IF EXISTS "#{nom}")) }
    rescue StandardError
      nil
    end

    def base_existe?(nom)
      administrer do |c|
        c.lignes("select 1 from pg_database where datname = #{c.echapper(nom)}").any?
      end
    end

    def administrer
      connexion = BasesDeTest::Connexion.ouvrir(BasesDeTest.configuration_serveur)
      yield connexion
    ensure
      connexion&.fermer
    end
end
