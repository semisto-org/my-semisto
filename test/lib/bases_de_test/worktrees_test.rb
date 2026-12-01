require "test_helper"
require "tmpdir"

# ── #1236 — LE RAMASSAGE DES WORKTREES D'AGENT TERMINÉS ─────────────────────
#
# Ce banc ne touche JAMAIS au dépôt de Michael. Chaque test se fabrique un dépôt
# complet dans un répertoire temporaire — une remote nue, un clone, et des
# worktrees qu'il met lui-même dans l'état voulu (mergé, sale, en vol, non
# poussé). C'est la seule façon d'éprouver un code qui SUPPRIME des répertoires
# de travail sans risquer d'en supprimer un vrai : le jour où la règle
# régressera, c'est un `/var/folders/…` jetable qui disparaîtra, pas une nuit de
# travail.
#
# Les deux sondes non déterministes — les processus (`lsof`) et l'horloge — sont
# INJECTÉES : `cwds:` et `maintenant:`. Un banc qui dépendrait de ce qui tourne
# sur la machine à l'instant du run mentirait un jour sur deux.
class BasesDeTestWorktreesTest < ActiveSupport::TestCase
  W = BasesDeTest::Worktrees

  setup do
    @env_origine = ENV.to_h.slice("TN_PURGE_BASES_ETAT", "TN_PURGE_WORKTREES",
                                  "TN_PURGE_WORKTREES_HEURES", "TN_MOTIF_WORKTREE_AGENT",
                                  "TN_ESPACE_SEUIL_GO", "TN_ESPACE_CHEMIN")
    @etat = Dir.mktmpdir("tn1236-etat")
    ENV["TN_PURGE_BASES_ETAT"] = @etat
    ENV.delete("TN_PURGE_WORKTREES")
    @racines = []
  end

  teardown do
    @racines.each { |d| FileUtils.remove_entry(d) if Dir.exist?(d) }
    FileUtils.remove_entry(@etat) if Dir.exist?(@etat)
    %w[TN_PURGE_BASES_ETAT TN_PURGE_WORKTREES TN_PURGE_WORKTREES_HEURES
       TN_MOTIF_WORKTREE_AGENT TN_ESPACE_SEUIL_GO TN_ESPACE_CHEMIN].each do |cle|
      @env_origine.key?(cle) ? ENV[cle] = @env_origine[cle] : ENV.delete(cle)
    end
  end

  # ── Le cas nominal : un worktree d'agent terminé s'en va ──────────────────
  test "un worktree d'agent propre, entièrement poussé et sans session est retiré" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-fini", "claude/issue-1-fini")

    rapport = ramasser(depot, cwds: [])

    assert_equal [ wt ], rapport.supprimes
    assert_empty rapport.echecs
    refute Dir.exist?(wt), "le répertoire de travail est toujours là"
    refute_includes worktrees_connus(depot), wt,
      "git worktree list le déclare encore vivant : il continuerait à protéger ses bases"
  end

  # ── L'INVARIANT DUR N° 1 : le travail non poussé ne disparaît jamais ──────
  test "un worktree porteur de commits non poussés n'est JAMAIS ramassé" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-inedit", "claude/issue-2-inedit")
    committer(wt, "inedit.txt", "trois mille lignes de B4\n", "Du travail que personne d'autre n'a")

    rapport = ramasser(depot, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt), "un worktree porteur de travail inédit a été supprimé"
    assert_equal "travail non poussé sur une remote", motif(depot, wt)
  end

  # ── LE PIÈGE NOMMÉ PAR L'ISSUE ────────────────────────────────────────────
  #
  # Une branche squash-mergée puis dont la référence de suivi a disparu ressort
  # « non poussée » au test des SHA. Les deux faces du piège sont éprouvées :
  # quand le CONTENU est prouvé en amont on ramasse, et dans tous les autres
  # cas — y compris « presque le même contenu » — on protège.
  test "une branche squash-mergée dont la référence de suivi a été élaguée est reconnue comme poussée" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-squash", "claude/issue-3-squash")
    committer(wt, "feature.txt", "le contenu livré\n", "La feature, côté branche")

    # Côté main : le MÊME diff, un autre SHA, poussé. C'est un squash-merge.
    committer(depot, "feature.txt", "le contenu livré\n", "La feature (#3) — squash")
    git!(depot, "push", "origin", "main")

    # Le test des SHA se trompe ici, et c'est le point du test.
    refute_empty git(depot, "log", "--format=%H", "HEAD", "--not", "--remotes", chdir: wt).last.strip,
      "le décor ne reproduit pas le piège : la branche n'apparaît pas « non poussée »"

    rapport = ramasser(depot, cwds: [])

    assert_equal [ wt ], rapport.supprimes
    refute Dir.exist?(wt)
  end

  test "une branche non poussée dont le contenu diffère de l'amont reste protégée" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-presque", "claude/issue-4-presque")
    committer(wt, "feature.txt", "le contenu livré, PLUS une ligne inédite\n", "Côté branche")

    committer(depot, "feature.txt", "le contenu livré\n", "La feature (#4) — squash")
    git!(depot, "push", "origin", "main")

    rapport = ramasser(depot, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt), "un contenu qui n'est PAS en amont a été jugé poussé"
  end

  test "un commit de fusion non poussé protège, car git cherry ne le regarde pas" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-fusion", "claude/issue-5-fusion")
    committer(wt, "cote-branche.txt", "branche\n", "Côté branche")
    committer(depot, "cote-main.txt", "main\n", "Côté main")
    git!(depot, "push", "origin", "main")
    git!(wt, "-c", "user.email=banc@example.test", "-c", "user.name=Banc",
         "merge", "--no-ff", "-m", "Fusion de main", "main")

    rapport = ramasser(depot, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt)
  end

  # ── L'INVARIANT DUR N° 2 : une session en vol est intouchable ─────────────
  test "un worktree dont le verrou nomme un pid VIVANT n'est jamais ramassé, même mergé" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-en-vol", "claude/issue-6-en-vol")
    verrouiller(depot, wt, "claude agent agent-en-vol (pid #{Process.pid} start Wed Sep 16 05:01:26 2026)")

    rapport = ramasser(depot, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt)
    assert_match(/session en vol \(verrou, pid #{Process.pid} vivant\)/, motif(depot, wt))
  end

  test "un worktree dont un processus a le cwd n'est jamais ramassé, verrou ou pas" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-occupe", "claude/issue-7-occupe")

    rapport = ramasser(depot, cwds: [ File.join(wt, "app", "models") ])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt)
    assert_equal "session en vol (un processus y a son cwd)", motif(depot, wt, cwds: [ File.join(wt, "sous", "dossier") ])
  end

  test "le verrou d'un pid MORT ne protège plus, et se lève explicitement" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-defunt", "claude/issue-8-defunt")
    defunt = pid_mort
    verrouiller(depot, wt, "claude agent agent-defunt (pid #{defunt} start Tue Sep 15 02:47:21 2026)")

    rapport = ramasser(depot, cwds: [])

    assert_equal [ wt ], rapport.supprimes, "un verrou devenu pierre tombale a protégé pour toujours"
    refute Dir.exist?(wt)
  end

  test "un verrou dont on ne sait pas lire le pid protège absolument" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-humain", "claude/issue-9-humain")
    verrouiller(depot, wt, "je reprends ça lundi, ne touche pas")

    rapport = ramasser(depot, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt)
    assert_match(/verrou sans pid lisible/, motif(depot, wt))
  end

  # ── Les autres verrous ────────────────────────────────────────────────────
  test "un arbre sale n'est jamais ramassé, et git refuserait de toute façon" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-sale", "claude/issue-10-sale")
    File.write(File.join(wt, "brouillon.txt"), "pas encore commité\n")

    rapport = ramasser(depot, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt)
    assert_equal "arbre sale (modifications ou fichiers non suivis)", motif(depot, wt)

    # Ceinture ET bretelles : même si le jugement se trompait un jour, le geste
    # nu (`remove` sans `--force`) refuse un arbre sale. C'est ce refus qu'on
    # vérifie ici, parce que c'est lui le dernier rempart.
    ok, _sortie = git(depot, "worktree", "remove", wt)
    refute ok, "git worktree remove sans --force a accepté un arbre sale"
    assert Dir.exist?(wt)
  end

  test "un worktree qui n'est pas un worktree d'agent n'est jamais ramassé" do
    depot = fabriquer_depot
    wt = File.join(File.dirname(depot), "revue-a-la-main")
    git!(depot, "worktree", "add", "--quiet", "-b", "revue/manuelle", wt)
    wt = File.realpath(wt)

    rapport = ramasser(depot, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt)
    assert_equal "pas un worktree d'agent", motif(depot, wt)
  end

  test "le dépôt principal est hors de portée" do
    depot = fabriquer_depot

    assert_equal "répertoire de travail principal", motif(depot, depot)
    assert_empty ramasser(depot, cwds: []).supprimes
  end

  test "la fenêtre d'âge protège un worktree actif il y a moins de douze heures" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-de-cette-nuit", "claude/issue-11-cette-nuit")

    # L'horloge de la passe est celle de MAINTENANT : le worktree vient de naître.
    rapport = W.ramasser(depot: depot, maintenant: Time.now, heures: 12, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt)
    assert_match(/actif il y a moins de 12 h/, motif(depot, wt, maintenant: Time.now))
  end

  # ── La sonde aveugle abandonne, elle ne conclut pas ───────────────────────
  test "sans sonde des processus, la passe entière est abandonnée" do
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-fini", "claude/issue-12-fini")

    rapport = W.ramasser(depot: depot, maintenant: Time.now + 48 * 3600, heures: 12, cwds: nil)

    assert_empty rapport.supprimes
    assert_match(/sonde des processus indisponible/, rapport.abandon.to_s)
    assert Dir.exist?(wt), "un worktree a été retiré alors qu'on ne pouvait pas savoir s'il travaillait"
    assert_includes File.read(BasesDeTest.fichier_journal), "passe abandonnée"
  end

  test "cwd_occupes rend nil plutôt qu'une liste vide quand la sonde ne dit rien" do
    # La distinction est l'invariant : « personne » et « je ne sais pas » ne
    # doivent jamais se confondre.
    stub_singleton(IO, :popen, ->(*_args, **_options, &_bloc) { "" }) do
      assert_nil W.cwd_occupes
    end
    skip "lsof indisponible ici" unless ENV["PATH"].to_s.split(":").any? { |d| File.executable?(File.join(d, "lsof")) } || File.executable?("/usr/sbin/lsof")

    assert_kind_of Array, W.cwd_occupes # la vraie sonde, sur cette machine
    assert_includes W.cwd_occupes, Dir.pwd, "la sonde ne voit même pas le processus qui l'interroge"
  end

  test "TN_PURGE_WORKTREES=0 coupe le ramassage des worktrees seul" do
    ENV["TN_PURGE_WORKTREES"] = "0"
    depot = fabriquer_depot
    wt = ajouter_worktree(depot, "agent-fini", "claude/issue-13-fini")

    rapport = W.ramasser(depot: depot, maintenant: Time.now + 48 * 3600, cwds: [])

    assert_empty rapport.supprimes
    assert Dir.exist?(wt)
    assert_match(/désactivé/, rapport.abandon.to_s)
  end

  test "un dépôt illisible ne lève pas et ne ramasse rien" do
    assert_nothing_raised do
      rapport = W.ramasser(depot: "/chemin/qui/n/existe/pas", maintenant: Time.now, cwds: [])
      assert_empty rapport.supprimes
      assert_equal 0, rapport.examines
    end
  end

  # ── LE SCÉNARIO DE LA NUIT, REJOUÉ ────────────────────────────────────────
  #
  # Six worktrees, un de chaque catégorie relevée le 2026-09-15, plus le dépôt
  # principal. La passe doit libérer LES BONS ET SEULEMENT LES BONS.
  test "la nuit du 2026-09-15 rejouée : les bons worktrees partent, et seulement eux" do
    depot = fabriquer_depot

    fini      = ajouter_worktree(depot, "agent-fini", "claude/issue-100-fini")
    defunt    = ajouter_worktree(depot, "agent-verrou-mort", "claude/issue-101-verrou-mort")
    en_vol    = ajouter_worktree(depot, "agent-en-vol", "claude/issue-102-en-vol")
    occupe    = ajouter_worktree(depot, "agent-occupe", "claude/issue-103-occupe")
    sale      = ajouter_worktree(depot, "agent-sale", "claude/issue-104-sale")
    inedit    = ajouter_worktree(depot, "agent-inedit", "claude/issue-105-inedit")

    verrouiller(depot, defunt, "claude agent agent-verrou-mort (pid #{pid_mort} start Mon Sep 15 02:47:21 2026)")
    verrouiller(depot, en_vol, "claude agent agent-en-vol (pid #{Process.pid} start Wed Sep 16 05:01:26 2026)")
    File.write(File.join(sale, "brouillon.txt"), "travail en cours\n")
    committer(inedit, "inedit.txt", "jamais poussé\n", "Trois mille lignes de B4")

    rapport = ramasser(depot, cwds: [ occupe ])

    assert_equal [ fini, defunt ].sort, rapport.supprimes.sort,
      "le ramassage n'a pas libéré exactement les worktrees terminés"
    assert_empty rapport.echecs

    [ fini, defunt ].each { |wt| refute Dir.exist?(wt), "#{wt} aurait dû partir" }
    [ en_vol, occupe, sale, inedit, depot ].each { |wt| assert Dir.exist?(wt), "#{wt} n'aurait jamais dû partir" }

    survivants = worktrees_connus(depot)
    assert_includes survivants, inedit
    refute_includes survivants, fini
  end

  # ── Le raccord avec les bases ─────────────────────────────────────────────
  test "les bases d'un worktree que la passe vient de retirer sont condamnées sans attendre la fenêtre" do
    parti = "/tmp/tn1236-worktree-parti-#{SecureRandom.hex(4)}"
    base = BasesDeTest.nom_pour(parti)
    connexion = ConnexionFactice.new(bases: {
      base => Time.now,                  # elle a servi il y a une seconde
      "#{base}_queue" => Time.now,
      "terranova_2026_test_tn1236_temoin" => Time.now # orpheline, mais jeune : elle reste
    })

    rapport = BasesDeTest::Passe.new(
      racine: Rails.root.to_s, maintenant: Time.now, connexion: connexion,
      motif: "terranova_2026_test_tn1236%", racines: [], jours: 7,
      worktrees: BasesDeTest::Worktrees::Rapport.new(
        examines: 1, candidats: [], supprimes: [ parti ], echecs: [], abandon: nil
      )
    ).executer

    assert_equal [ base, "#{base}_queue" ].sort, rapport.supprimees.sort,
      "les bases d'un worktree retiré à l'instant attendent encore sept jours"
    refute_includes rapport.supprimees, "terranova_2026_test_tn1236_temoin"
  end

  test "sans worktree retiré, la fenêtre d'âge garde toute son autorité" do
    connexion = ConnexionFactice.new(bases: { "terranova_2026_test_tn1236_jeune" => Time.now })

    rapport = BasesDeTest::Passe.new(
      racine: Rails.root.to_s, maintenant: Time.now, connexion: connexion,
      motif: "terranova_2026_test_tn1236%", racines: [], jours: 7
    ).executer

    assert_empty rapport.supprimees
    assert_equal 1, rapport.trop_jeunes
  end

  test "construire une Passe ne peut pas retirer un worktree par inadvertance" do
    # Le défaut est l'abstention : `worktrees:` vaut `nil`, et seul
    # `ramasser_si_besoin` demande `:auto`.
    rapport = nil
    stub_singleton(BasesDeTest::Worktrees, :ramasser, ->(**_options) { flunk "la passe a touché aux worktrees sans qu'on le demande" }) do
      rapport = BasesDeTest::Passe.new(
        racine: Rails.root.to_s, maintenant: Time.now,
        connexion: ConnexionFactice.new(bases: {}), motif: "terranova_2026_test_tn1236%", racines: []
      ).executer
    end

    assert_nil rapport.worktrees
  end

  test "une panne du ramassage des worktrees ne fait pas échouer la passe des bases" do
    connexion = ConnexionFactice.new(bases: {})

    stub_singleton(BasesDeTest::Worktrees, :ramasser, ->(**_options) { raise Errno::ENOENT, "git" }) do
      assert_nothing_raised do
        BasesDeTest::Passe.new(
          racine: Rails.root.to_s, maintenant: Time.now, connexion: connexion,
          motif: "terranova_2026_test_tn1236%", racines: [], worktrees: :auto
        ).executer
      end
    end
    assert_includes File.read(BasesDeTest.fichier_journal), "worktrees : passe abandonnée"
  end

  # ── Outillage ─────────────────────────────────────────────────────────────

  class ConnexionFactice
    def initialize(bases:) = @bases = bases
    def lignes(sql)
      return [ [ "4096" ] ] if sql.include?("pg_database_size")

      @bases.map { |nom, date| [ nom, date.to_f.to_s ] }
    end
    def executer(_sql) = nil
    def echapper(valeur) = "'#{valeur}'"
    def fermer = nil
  end

  private
    def ramasser(depot, cwds:, maintenant: Time.now + 48 * 3600, heures: 12)
      W.ramasser(depot: depot, maintenant: maintenant, heures: heures, cwds: cwds)
    end

    def motif(depot, chemin, cwds: [], maintenant: Time.now + 48 * 3600)
      verdict = W.juger(depot: depot, maintenant: maintenant, cwds: cwds, heures: 12)
        .find { |v| v.chemin == chemin }
      assert verdict, "aucun verdict pour #{chemin}"
      verdict.motif
    end

    def worktrees_connus(depot) = W.lire(depot).map(&:chemin)

    # Un dépôt complet et jetable : une remote nue + un clone, pour que
    # `--remotes`, `origin/HEAD` et `git cherry` aient tous un sens réel.
    def fabriquer_depot
      racine = Dir.mktmpdir("tn1236-depot")
      @racines << racine
      origine = File.join(racine, "origine.git")
      depot = File.join(racine, "depot")

      git!(nil, "init", "--quiet", "--bare", "--initial-branch=main", origine)
      git!(nil, "clone", "--quiet", origine, depot)
      git!(depot, "config", "user.email", "banc@example.test")
      git!(depot, "config", "user.name", "Banc")
      git!(depot, "config", "commit.gpgsign", "false")
      File.write(File.join(depot, ".gitignore"), ".claude/\n")
      committer(depot, ".gitignore", ".claude/\n", "Le socle")
      git!(depot, "push", "--quiet", "-u", "origin", "main")
      # Ce que `git clone` pose normalement, et dont dépend `branche_amont`.
      git!(depot, "symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main")
      # `git worktree add` résout le chemin RÉEL : sur macOS, `/var/folders/…`
      # devient `/private/var/folders/…`. Comparer les deux formes rendrait ce
      # banc rouge selon la plateforme plutôt que selon le code.
      File.realpath(depot)
    end

    def ajouter_worktree(depot, nom, branche)
      chemin = File.join(File.dirname(depot), "depot", ".claude", "worktrees", nom)
      git!(depot, "worktree", "add", "--quiet", "-b", branche, chemin)
      File.realpath(chemin)
    end

    def verrouiller(depot, chemin, raison) = git!(depot, "worktree", "lock", "--reason", raison, chemin)

    # `add -A` est proscrit ici : les worktrees du banc sont NICHÉS dans le
    # dépôt (comme les vrais, sous `.claude/worktrees/`), et `add -A` les
    # embarquerait comme lien de sous-module — le diff du commit de `main`
    # cesserait alors d'être identique à celui de la branche, et le banc du
    # squash-merge mesurerait son propre décor au lieu du code.
    def committer(chemin, fichier, contenu, message)
      File.write(File.join(chemin, fichier), contenu)
      git!(chemin, "add", "--", fichier)
      git!(chemin, "-c", "user.email=banc@example.test", "-c", "user.name=Banc",
           "-c", "commit.gpgsign=false", "commit", "--quiet", "-m", message)
    end

    # Un pid dont on est SÛR qu'il est mort : on en fabrique un et on l'enterre.
    def pid_mort
      pid = Process.spawn("/bin/sh", "-c", "exit 0", out: File::NULL, err: File::NULL)
      Process.wait(pid)
      pid
    end

    def git(depot, *args, chdir: nil)
      W.git(*args, chdir: chdir || depot)
    end

    def git!(depot, *args)
      commande = [ "git" ]
      commande.concat([ "-C", depot.to_s ]) if depot
      commande.concat(args.map(&:to_s))
      sortie = IO.popen(commande, err: [ :child, :out ], &:read)
      assert $?.success?, "#{commande.join(' ')} a échoué :\n#{sortie}"
      sortie
    end
end
