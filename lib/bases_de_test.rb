# ── #1191 — LES BASES DE TEST ORPHELINES SE RAMASSENT TOUTES SEULES ──────────
#
# #968 a rendu la base de test propre à chaque RÉPERTOIRE DE TRAVAIL : deux
# clones, deux worktrees, l'agent nocturne et une session interactive ne
# s'écrasent plus. C'est un bon choix — 60 erreurs d'interblocage en moins, la
# suite de 435 s à 201 s. Mais rien ne reprenait la base quand le répertoire
# disparaissait, et ces répertoires sont jetables par nature : chaque nuit
# l'agent en crée, chaque revue en crée, chaque `git worktree remove` en efface
# — en laissant derrière lui une base primaire, une base de file, et jusqu'à
# dix bases de workers pour chacune.
#
# Mesuré le 2026-09-10 : 1380 bases, 28 Go, dont 866 orphelines ; le disque à
# 1,9 Gio libres sur 460, Chrome tué en plein banc système (447
# `InvalidSessionIdError` en cascade), deux bancs perdus. La purge manuelle a
# rendu 16 Go. Le mécanisme n'était pas en cause, son RAMASSAGE l'était :
# personne ne pense à lancer un ramasse-miettes.
#
# ── LE DÉFAUT RETENU : AUTOMATIQUE, MAIS PRUDENT PAR CONSTRUCTION ────────────
#
# La règle du projet est qu'une suppression se confirme. Une base de test n'est
# pourtant pas de la donnée : elle se reconstruit depuis le schéma en quelques
# secondes, et son répertoire n'existe plus. On supprime donc sans demander,
# mais seulement au bout de QUATRE verrous, tous nécessaires :
#
#   1. le nom porte le préfixe des bases de test (`terranova_2026_test…`) —
#      jamais le développement, jamais la production, jamais une autre appli ;
#   2. aucun répertoire de travail VIVANT ne revendique ce nom (voir plus bas :
#      le registre, qui est ce qui rend ce verrou vrai entre clones) ;
#   3. la base n'a pas été touchée depuis `TN_PURGE_BASES_JOURS` jours (7) —
#      un répertoire momentanément absent, ou monté ailleurs, récupère la
#      sienne ; un âge qu'on n'arrive pas à lire PROTÈGE, il ne condamne pas ;
#   4. une passe par 24 h au plus, à budget de temps borné, et toute erreur est
#      notée puis avalée : le ramassage ne doit JAMAIS faire échouer ni ralentir
#      ce à quoi il s'accroche (une suite de tests).
#
# ── POURQUOI UN REGISTRE DE RACINES, ET PAS SEULEMENT `git worktree list` ────
#
# `script/purge_bases_test.rb` protégeait les bases des worktrees VIVANTS, en
# lisant `git worktree list`. Ça ne voit qu'UN dépôt : celui d'où l'on parle.
# Or il y en a au moins deux sur cette machine — `~/code/terranova-2026`
# (session interactive) et `~/code/nightly/repos/terranova-2026` (agent
# nocturne, et ses ~60 worktrees). Vérifié le 2026-09-12 : depuis le clone
# nocturne, `git worktree list` ne mentionne pas le clone interactif, dont les
# 22 bases (actives le matin même) auraient donc été classées ORPHELINES. Le
# seul rempart aurait été la fenêtre d'âge — trop mince pour un invariant dur.
#
# Le registre corrige ça à la racine : chaque suite qui démarre inscrit SON
# chemin dans un fichier commun à la machine. Une base est protégée si l'un des
# chemins connus (registre ∪ `git worktree list`) existe encore sur le disque et
# donne ce nom. Un chemin qu'on n'a jamais vu booter reste couvert par la
# fenêtre d'âge ; un chemin vu et toujours présent est protégé POUR TOUJOURS,
# même s'il dort un mois.
#
# ── #1236 — LE TROU QUE CE MÉCANISME AVAIT ENCORE ───────────────────────────
#
# « Vivant » voulait dire « le chemin existe encore ». Un worktree d'agent
# abandonné par une session morte existe encore, donc protégeait encore — pour
# toujours. Plus il y avait de nuits, moins le ramassage ramassait : 1044 bases
# et 20 Go le 2026-09-15, dont 12 % seulement purgeables, disque à zéro, un run
# mort en `PG::DiskFull`. La passe retire donc maintenant AUSSI les worktrees
# d'agent terminés, avant de compter les protégés — la règle complète, et sa
# justification, sont dans `lib/bases_de_test/worktrees.rb`.
#
#   TN_PURGE_BASES=0            coupe entièrement le ramassage
#   TN_PURGE_BASES_JOURS=30     élargit la fenêtre (défaut : 7)
#   TN_PURGE_BASES_BUDGET=10    secondes consacrées aux suppressions, par passe
#   TN_PURGE_BASES_ETAT=…       où vivent registre, journal et horodatage
#   TN_PURGE_WORKTREES=0        coupe le ramassage des worktrees seul
#   TN_PURGE_WORKTREES_HEURES=48  élargit sa fenêtre (défaut : 12)
#   TN_ESPACE_SEUIL_GO=20       seuil du garde-fou d'espace (défaut : 10)
#   TN_ESPACE_CHEMIN=…          système de fichiers mesuré (défaut : $HOME)
#
# ── `TN_PURGE_BASES=0` : DÉBOGAGE LOCAL, JAMAIS UN AGENT NOCTURNE ───────────
#
# Ce réglage ne rend service à personne d'autre qu'à celui qui débogue CE
# fichier. La consigne de l'agent nocturne a longtemps suggéré de le poser
# « pour ne pas perturber les autres agents » : c'est exactement l'inverse qui
# se produit. La passe ne tourne qu'une fois par 24 h pour la machine entière,
# ne coûte rien quand il n'y a rien à faire, et est la SEULE défense contre le
# disque plein qui, lui, tue tous les agents à la fois. Un agent qui le pose se
# croit courtois et désarme la machine. Il est donc annoncé à voix haute quand
# il est posé, pour qu'on voie qui l'a fait.
#
# Le journal se relit : `cat ~/.terranova-2026/ramassage.log`.
require "zlib"
require "json"
require "fileutils"

module BasesDeTest
  # Le préfixe est le premier verrou : tout ce qui ne le porte pas est hors de
  # portée du ramassage, définitivement. `terranova_2026_development` et
  # `terranova_2026_production` ne peuvent pas le porter.
  PREFIXE = "terranova_2026_test".freeze
  MOTIF = "#{PREFIXE}%".freeze

  JOURS_DEFAUT = 7
  BUDGET_DEFAUT = 10       # secondes de suppressions par passe
  INTERVALLE_PASSE = 24 * 60 * 60

  # ── #1236 — LE GARDE-FOU D'ESPACE ─────────────────────────────────────────
  #
  # Le 2026-09-15, une suite a tourné trente minutes avant de mourir en
  # `PG::DiskFull` ; le harnais lui-même ne pouvait plus écrire ses fichiers de
  # sortie, donc plus rien ne pouvait seulement RAPPORTER la panne. Le coût
  # n'est pas le disque plein : c'est de l'apprendre trente minutes trop tard,
  # au milieu d'une pile d'erreurs qui ressemblent à un défaut applicatif (1403
  # `InvalidSessionIdError`, `chrome not reachable`).
  #
  # 10 Go, parce qu'il faut que le seuil soit franchi AVANT que la machine ne
  # devienne inutilisable, pas au moment où elle l'est déjà. Repères mesurés :
  # une famille de bases (primaire + file + jusqu'à dix workers) pèse ~200 Mo ;
  # un banc système ajoute ~1 Go de profils Chrome et de journaux ; le
  # 2026-09-10 l'alerte tirée à 1,9 Gio libres arrivait déjà trop tard, Chrome
  # ne démarrait plus. 10 Go laisse environ dix fois le pire besoin d'un run et
  # garde la machine utilisable pendant qu'on nettoie.
  #
  # On mesure `$HOME` : sur ce poste, le volume de données APFS porte à la fois
  # `~` et le cluster PostgreSQL de Homebrew. `TN_ESPACE_CHEMIN` vise ailleurs
  # si un jour ce n'est plus vrai.
  SEUIL_ESPACE_GO_DEFAUT = 10.0

  # ── Le nom d'une base, dérivé du chemin du répertoire de travail ───────────
  # Même règle que `config/database.yml` (#968), volontairement recopiée : le
  # fichier YAML est évalué bien avant que l'autochargement n'existe. Le test
  # `test/lib/bases_de_test_test.rb` vérifie que les deux ne divergent pas — il
  # compare ce calcul au nom de la base RÉELLEMENT utilisée par la suite.
  def self.nom_pour(racine)
    base = File.basename(racine).downcase.gsub(/[^a-z0-9]+/, "_")[0, 24]
    "#{PREFIXE}_#{base}_#{Zlib.crc32(racine.to_s).to_s(16)}"
  end

  # ── L'état, commun à toute la machine ──────────────────────────────────────
  # Volontairement hors du dépôt : `tmp/` est propre à chaque répertoire de
  # travail, donc un horodatage posé là autoriserait autant de passes par jour
  # qu'il y a de worktrees — soixante, ici.
  def self.dossier_etat
    ENV.fetch("TN_PURGE_BASES_ETAT") { File.join(Dir.home, ".terranova-2026") }
  end

  def self.fichier_racines = File.join(dossier_etat, "racines.txt")
  def self.fichier_journal = File.join(dossier_etat, "ramassage.log")
  def self.fichier_passe   = File.join(dossier_etat, "derniere-passe")

  # ── Le registre des répertoires de travail ────────────────────────────────
  # Une ligne = un chemin absolu. Ajout seulement, et seulement si absent : sur
  # le chemin normal c'est une lecture de fichier de quelques kilo-octets.
  def self.enregistrer_racine(racine)
    racine = File.expand_path(racine.to_s)
    connues = racines_du_registre
    return connues if connues.include?(racine)

    FileUtils.mkdir_p(dossier_etat)
    File.open(fichier_racines, "a") { |f| f.flock(File::LOCK_EX); f.puts(racine) }
    connues << racine
  rescue SystemCallError, IOError
    # Un registre qu'on ne peut pas écrire ne doit pas empêcher une suite de
    # tourner : on perd une protection, pas un run.
    racines_du_registre
  end

  def self.racines_du_registre
    File.readlines(fichier_racines, chomp: true).reject(&:empty?).uniq
  rescue SystemCallError, IOError
    []
  end

  # Les worktrees du dépôt courant — la source d'origine (#968), gardée : elle
  # couvre les répertoires qui n'ont jamais lancé de suite.
  def self.racines_git(racine = Dir.pwd)
    sortie = IO.popen(
      [ "git", "-C", racine.to_s, "worktree", "list", "--porcelain" ],
      err: File::NULL, &:read
    )
    sortie.to_s.scan(/^worktree (.+)$/).flatten
  rescue StandardError
    []
  end

  # Les VOISINS d'un répertoire connu. Un worktree se crée par convention à côté
  # de son dépôt (`~/code/terranova-2026`, `~/code/terranova-2026-wt-1075`) ;
  # depuis un autre clone, `git worktree list` ne les voit pas et le registre ne
  # connaît que ceux qui ont déjà lancé une suite. Un coup d'œil au répertoire
  # parent les rattrape tous, même ceux qui n'ont jamais rien lancé. Est retenu
  # ce qui ressemble à une copie de ce dépôt : un `config/database.yml` et un
  # `.git`. Sur-protéger ne coûte qu'une base qu'on ramassera plus tard ;
  # sous-protéger casse le décor de quelqu'un.
  def self.racines_voisines(racines)
    racines.map { |r| File.dirname(r) }.uniq.flat_map do |parent|
      Dir.glob(File.join(parent, "*")).select do |voisin|
        File.exist?(File.join(voisin, "config", "database.yml")) &&
          File.exist?(File.join(voisin, ".git"))
      end
    end
  rescue SystemCallError
    []
  end

  # Les répertoires de travail qui EXISTENT ENCORE. C'est le verrou n° 2 : un
  # chemin disparu ne protège plus rien, un chemin présent protège pour
  # toujours.
  def self.racines_vivantes(racine_courante: Dir.pwd)
    connues = (racines_du_registre + racines_git(racine_courante) + [ File.expand_path(racine_courante.to_s) ])
      .uniq
      .select { |r| Dir.exist?(r) }

    (connues + racines_voisines(connues)).uniq
  end

  # Les noms de base qu'aucune passe ne doit toucher.
  def self.proteges(racines: racines_vivantes, base_courante: nil)
    noms = racines.map { |r| nom_pour(r) }
    noms << base_courante if base_courante
    # `TEST_DATABASE` prime sur le nommage par chemin (#968) : si quelqu'un vise
    # une base précise, elle est vivante par définition.
    noms << ENV["TEST_DATABASE"] if ENV["TEST_DATABASE"].present?
    noms.compact.uniq
  end

  # ── La règle de parenté (reprise telle quelle de #968) ─────────────────────
  # `…_0`, `…_1`, `…_queue`, `…_queue_2` appartiennent à leur base mère : on les
  # protège avec elle, et on les ramasse avec elle.
  def self.orphelines(noms:, proteges:)
    noms.reject { |d| proteges.any? { |p| d == p || d.start_with?("#{p}_") } }
  end

  # La base MÈRE d'un nom : `X_queue_3` → `X_queue` → `X`, `X_0` → `X`.
  # Sert à dater une FAMILLE plutôt qu'une base isolée. Sans ça, un worker
  # inutilisé depuis huit jours serait supprimé alors que sa mère, elle, a
  # servi ce matin — on casserait le décor d'un répertoire bien vivant, juste
  # invisible d'ici. Un `_2` supprimé se recrée tout seul, mais le bruit et le
  # doute, eux, coûtent une enquête.
  def self.famille(nom)
    nom.sub(/_\d+\z/, "").sub(/_queue\z/, "")
  end

  def self.jours_de_grace
    Integer(ENV.fetch("TN_PURGE_BASES_JOURS", JOURS_DEFAUT))
  rescue ArgumentError, TypeError
    JOURS_DEFAUT
  end

  def self.budget_secondes
    Float(ENV.fetch("TN_PURGE_BASES_BUDGET", BUDGET_DEFAUT))
  rescue ArgumentError, TypeError
    BUDGET_DEFAUT
  end

  def self.actif?
    return false if ENV["TN_PURGE_BASES"] == "0"
    return false if ENV["CI"].present? # runner jetable : rien à ramasser

    true
  end

  # ── Le garde-fou d'espace ─────────────────────────────────────────────────

  def self.chemin_surveille = ENV["TN_ESPACE_CHEMIN"].presence || Dir.home

  def self.seuil_espace_octets
    (Float(ENV.fetch("TN_ESPACE_SEUIL_GO", SEUIL_ESPACE_GO_DEFAUT)) * 1024**3).to_i
  rescue ArgumentError, TypeError
    (SEUIL_ESPACE_GO_DEFAUT * 1024**3).to_i
  end

  # `df -Pk` est POSIX : même sortie sur macOS et sur Linux, quatrième colonne
  # = kilo-octets disponibles. `nil` quand on n'a pas pu lire — et un espace
  # qu'on ne sait pas lire ne déclenche RIEN : une fausse alerte en première
  # ligne de chaque run vaudrait vite plus rien du tout.
  def self.octets_libres(chemin = chemin_surveille)
    sortie = IO.popen([ "df", "-Pk", chemin.to_s ], err: File::NULL, &:read).to_s
    champs = sortie.lines.last.to_s.split
    return nil if champs.size < 4

    Integer(champs[3]) * 1024
  rescue StandardError
    nil
  end

  def self.alerte_espace(libres: nil, seuil: nil, chemin: chemin_surveille)
    libres = octets_libres(chemin) if libres.nil?
    seuil ||= seuil_espace_octets
    return nil if libres.nil? || libres >= seuil

    format(
      "[espace] ALERTE — %.1f Go libres sur %s (seuil %.1f Go). Une suite peut mourir en " \
      "PG::DiskFull en cours de route. À faire MAINTENANT : " \
      "bin/rails runner script/purge_bases_test.rb (liste), puis CONFIRM=oui-supprimer pour libérer.",
      libres.to_f / 1024**3, chemin, seuil.to_f / 1024**3
    )
  end

  # Volontairement APRÈS la passe de ramassage : si la passe vient de rendre
  # 10 Go, l'alerte serait un mensonge. Reste en tête de run, donc bien avant la
  # première assertion.
  def self.alerter_si_disque_plein
    ligne = alerte_espace
    return nil if ligne.nil?

    puts ligne
    journaliser(ligne)
    ligne
  rescue StandardError => e
    journaliser("garde-fou d'espace muet : #{e.class} — #{e.message}")
    nil
  end

  # ── Le point d'accroche ────────────────────────────────────────────────────
  # Appelé au chargement de `test/test_helper.rb`, donc par TOUTE suite —
  # `bin/rails test` comme `bin/system-tests`. Ne lève jamais, ne parle que
  # lorsqu'il a supprimé quelque chose.
  #
  # Chemin normal (horodatage frais) : aucune connexion, aucune requête, une
  # lecture de `mtime`. Chemin de passe : UNE requête d'inventaire (10 ms pour
  # 784 bases, mesuré le 2026-09-12), et rien de plus s'il n'y a pas
  # d'orpheline.
  def self.ramasser_si_besoin(racine: Rails.root.to_s, maintenant: Time.now)
    return annoncer_ramassage_coupe unless actif?

    enregistrer_racine(racine)
    return nil unless passe_due?(maintenant)

    marquer_passe(maintenant)
    rapport = Passe.new(racine: racine, maintenant: maintenant, worktrees: :auto).executer
    puts rapport.resume if rapport&.quelque_chose_a_dire?
    rapport
  rescue StandardError => e
    # ISC-1203 — le ramassage ne fait JAMAIS échouer ce à quoi il s'accroche.
    journaliser("passe abandonnée : #{e.class} — #{e.message}")
    nil
  end

  # #1236 — un désarmement silencieux est un désarmement définitif : personne
  # ne cherche ce qui ne se voit pas. Le dire coûte une ligne, et seulement à
  # celui qui l'a posé (`CI` reste muet : un runner jetable n'a rien à ramasser,
  # ce n'est pas un choix de quelqu'un).
  def self.annoncer_ramassage_coupe
    return nil unless ENV["TN_PURGE_BASES"] == "0"

    puts "[bases] ramassage DÉSARMÉ par TN_PURGE_BASES=0 — réservé au débogage local. " \
         "Un agent nocturne ne doit pas le poser (#1236) : c'est la seule défense contre le disque plein."
    nil
  end

  def self.passe_due?(maintenant = Time.now)
    derniere = File.mtime(fichier_passe)
    (maintenant - derniere) > INTERVALLE_PASSE
  rescue SystemCallError
    true # jamais de passe : c'est la première
  end

  def self.marquer_passe(maintenant = Time.now)
    FileUtils.mkdir_p(dossier_etat)
    FileUtils.touch(fichier_passe, mtime: maintenant)
  rescue SystemCallError, IOError
    nil
  end

  def self.journaliser(ligne, maintenant: Time.now)
    FileUtils.mkdir_p(dossier_etat)
    File.open(fichier_journal, "a") do |f|
      f.flock(File::LOCK_EX)
      f.puts("#{maintenant.strftime('%Y-%m-%d %H:%M:%S')} #{ligne}")
    end
  rescue SystemCallError, IOError
    nil
  end

  # ── Ce qu'une passe a fait ────────────────────────────────────────────────
  Rapport = Struct.new(:examinees, :protegees, :orphelines, :trop_jeunes, :supprimees, :octets, :echecs, :restantes, :worktrees, keyword_init: true) do
    def quelque_chose_a_dire? = supprimees.any? || echecs.any? || worktrees&.quelque_chose_a_dire?

    def octets_lisibles
      unites = [ [ 1024**3, "Go" ], [ 1024**2, "Mo" ], [ 1024, "ko" ] ]
      seuil, unite = unites.find { |s, _| octets >= s }
      seuil ? format("%.1f %s", octets.to_f / seuil, unite) : "#{octets} o"
    end

    def resume
      lignes = []
      lignes << worktrees.resume if worktrees&.quelque_chose_a_dire?
      if supprimees.any? || echecs.any?
        morceaux = [ "[bases] #{supprimees.size} base(s) de test orpheline(s) supprimée(s), #{octets_lisibles} rendus" ]
        morceaux << "#{echecs.size} refus (notés dans #{BasesDeTest.fichier_journal})" if echecs.any?
        morceaux << "#{restantes} restante(s) pour la prochaine passe" if restantes.to_i.positive?
        lignes << morceaux.join(" · ")
      end
      lignes.join("\n")
    end
  end

  # ── Une connexion minimale, volontairement HORS ActiveRecord ──────────────
  # Deux raisons. D'abord `DROP DATABASE` ne s'exécute pas dans une transaction,
  # et les tests du projet sont transactionnels. Ensuite le point d'accroche est
  # le chargement de `test_helper.rb`, c'est-à-dire AVANT le fork des workers
  # parallèles : y établir une connexion ActiveRecord serait une connexion
  # héritée par des processus fils, exactement ce que Rails passe son temps à
  # défaire. Un `PG::Connection` ouvert puis refermé dans la foulée n'a aucune
  # de ces conséquences.
  class Connexion
    def self.ouvrir(configuration)
      require "pg"
      params = {
        host: configuration[:host], port: configuration[:port],
        user: configuration[:username], password: configuration[:password],
        dbname: "postgres", connect_timeout: 5
      }.compact
      new(PG::Connection.new(**params))
    end

    def initialize(pg) = @pg = pg

    def lignes(sql) = @pg.exec(sql).values
    def executer(sql) = @pg.exec(sql)
    def echapper(valeur) = "'#{@pg.escape_string(valeur.to_s)}'"
    def fermer = @pg.close
  end

  # La configuration du serveur, prise sur la base primaire de l'environnement
  # courant. On ne s'en sert que pour savoir OÙ se connecter.
  def self.configuration_serveur
    ActiveRecord::Base.configurations
      .configs_for(env_name: Rails.env, name: "primary", include_hidden: true)
      .configuration_hash
  end

  # ── La passe elle-même ────────────────────────────────────────────────────
  class Passe
    def initialize(racine:, maintenant: Time.now, connexion: nil, motif: MOTIF,
                   jours: nil, budget: nil, racines: nil, base_courante: nil,
                   worktrees: nil)
      @racine = racine
      @maintenant = maintenant
      @connexion = connexion
      @connexion_fournie = !connexion.nil?
      @motif = motif
      @jours = jours || BasesDeTest.jours_de_grace
      @budget = budget || BasesDeTest.budget_secondes
      @racines = racines
      @base_courante = base_courante
      # `:auto` = la vraie passe, et SEUL `ramasser_si_besoin` la demande ; un
      # rapport tout fait = un banc qui injecte ; `nil` (défaut) = on ne touche
      # à aucun worktree. Le défaut est l'abstention À DESSEIN : construire une
      # `Passe` ne doit jamais pouvoir effacer un répertoire de travail par
      # inadvertance — ni depuis un banc, ni depuis `script/purge_bases_test.rb`,
      # ni depuis une console.
      @worktrees = worktrees
    end

    def executer
      # #1236 — LES WORKTREES D'ABORD, ET C'EST TOUT L'ORDRE QUI COMPTE : ce
      # sont eux qui décrètent quelles bases sont protégées. Les retirer après
      # avoir compté les protégés ne libérerait rien avant la passe suivante,
      # c'est-à-dire avant 24 h.
      rapport_wt = ramasser_worktrees

      connexion = @connexion ||= BasesDeTest::Connexion.ouvrir(BasesDeTest.configuration_serveur)
      inventaire = inventorier(connexion)
      proteges = BasesDeTest.proteges(
        racines: @racines || BasesDeTest.racines_vivantes(racine_courante: @racine),
        base_courante: @base_courante
      )
      orphelines = BasesDeTest.orphelines(noms: inventaire.keys, proteges: proteges)
      mures, jeunes = separer_par_age(orphelines, inventaire)

      # Les bases des worktrees que CETTE passe vient de retirer n'ont pas à
      # attendre la fenêtre de sept jours. Cette fenêtre existe pour le doute —
      # « un répertoire momentanément absent, ou monté ailleurs, récupère la
      # sienne » — et ici il n'y a pas de doute : on a retiré le répertoire
      # nous-mêmes, à l'instant, après six verrous, et on sait pourquoi. C'est
      # ce qui transforme le ramassage des worktrees en espace disque LA NUIT
      # MÊME plutôt que la semaine suivante (relevé du 2026-09-15 : 572 bases et
      # 9,6 Go tenaient aux seuls worktrees mergés).
      condamnees = bases_des_worktrees_retires(rapport_wt, orphelines)
      mures = (mures + condamnees).uniq
      jeunes -= condamnees

      supprimees, octets, echecs, restantes = supprimer(connexion, mures)

      rapport = Rapport.new(
        examinees: inventaire.size, protegees: proteges.size, orphelines: orphelines.size,
        trop_jeunes: jeunes.size, supprimees: supprimees, octets: octets,
        echecs: echecs, restantes: restantes, worktrees: rapport_wt
      )
      tracer(rapport)
      rapport
    ensure
      @connexion.fermer if @connexion && !@connexion_fournie
    end

    def ramasser_worktrees
      return @worktrees unless @worktrees == :auto

      BasesDeTest::Worktrees.ramasser(depot: @racine, maintenant: @maintenant)
    rescue StandardError => e
      # ISC-1203, étendu : le ramassage des worktrees ne peut pas davantage
      # faire échouer une suite que celui des bases.
      BasesDeTest.journaliser("worktrees : passe abandonnée — #{e.class} : #{e.message}", maintenant: @maintenant)
      nil
    end

    # Seules les bases DÉJÀ classées orphelines sont concernées : on ne
    # court-circuite que la fenêtre d'âge, jamais le calcul des protections.
    def bases_des_worktrees_retires(rapport_wt, orphelines)
      retires = rapport_wt.respond_to?(:supprimes) ? rapport_wt.supprimes.to_a : []
      return [] if retires.empty?

      familles = retires.map { |chemin| BasesDeTest.nom_pour(chemin) }
      orphelines.select { |nom| familles.any? { |f| nom == f || nom.start_with?("#{f}_") } }
    end

    # UNE requête, et elle ne demande PAS les tailles : `pg_database_size` sur
    # 784 bases coûte 20 s (mesuré le 2026-09-12) là où le seul inventaire des
    # noms et des dates coûte 10 ms. La taille ne se paie que sur les bases
    # qu'on va vraiment supprimer.
    def inventorier(connexion)
      sql = <<~SQL.squish
        select d.datname,
               extract(epoch from (pg_stat_file('base/' || d.oid::text, true)).modification)
        from pg_database d
        where d.datname like #{connexion.echapper(@motif)}
        order by 1
      SQL
      connexion.lignes(sql).to_h { |nom, epoch| [ nom, epoch.to_s.empty? ? nil : Time.at(epoch.to_f) ] }
    rescue StandardError => e
      # `pg_stat_file` demande le superutilisateur (ou `pg_read_server_files`).
      # Sans date, on ne sait pas si une base dort depuis un mois ou depuis une
      # minute : on ne supprime RIEN plutôt que de deviner.
      BasesDeTest.journaliser("inventaire impossible (#{e.class}) — aucune suppression : #{e.message}")
      {}
    end

    # Verrou n° 3 — la fenêtre d'âge, appliquée par FAMILLE.
    # Une date illisible protège toute la famille : on ne devine pas.
    def separer_par_age(orphelines, inventaire)
      mures, jeunes = [], []
      orphelines.group_by { |nom| BasesDeTest.famille(nom) }.each_value do |membres|
        dates = membres.map { |nom| inventaire[nom] }
        (assez_vieille?(dates) ? mures : jeunes).concat(membres)
      end
      [ mures, jeunes ]
    end

    def assez_vieille?(dates)
      return false if dates.empty? || dates.any?(&:nil?)

      (@maintenant - dates.max) > @jours * 24 * 60 * 60
    end

    def supprimer(connexion, noms)
      supprimees, echecs, octets = [], [], 0
      debut = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      restantes = 0

      noms.each_with_index do |nom, index|
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) - debut > @budget
          restantes = noms.size - index
          break
        end
        # Ceinture ET bretelles : même arrivé ici, un nom qui ne porte pas le
        # préfixe des bases de test n'est pas supprimable.
        next unless nom.start_with?(BasesDeTest::PREFIXE)

        begin
          taille = taille_de(connexion, nom)
          connexion.executer(%(DROP DATABASE IF EXISTS "#{nom}"))
          supprimees << nom
          octets += taille
        rescue StandardError => e
          # ISC-1203 — PostgreSQL refuse de supprimer une base à laquelle
          # quelqu'un est connecté ; c'est même une protection de plus. On note
          # et on continue.
          echecs << [ nom, "#{e.class}: #{e.message.lines.first.to_s.strip}" ]
        end
      end

      [ supprimees, octets, echecs, restantes ]
    end

    def taille_de(connexion, nom)
      connexion.lignes("select pg_database_size(#{connexion.echapper(nom)})").flatten.first.to_i
    rescue StandardError
      0
    end

    def tracer(rapport)
      BasesDeTest.journaliser(
        "passe depuis #{@racine} — #{rapport.examinees} bases, #{rapport.protegees} répertoires vivants, " \
        "#{rapport.orphelines} orphelines (#{rapport.trop_jeunes} trop jeunes, fenêtre #{@jours} j) → " \
        "#{rapport.supprimees.size} supprimées, #{rapport.octets_lisibles} rendus" \
        "#{", #{rapport.restantes} reportées" if rapport.restantes.to_i.positive?}",
        maintenant: @maintenant
      )
      rapport.supprimees.each { |nom| BasesDeTest.journaliser("  supprimée : #{nom}", maintenant: @maintenant) }
      rapport.echecs.each { |nom, raison| BasesDeTest.journaliser("  refusée : #{nom} — #{raison}", maintenant: @maintenant) }
    end
  end
end
