# ── #1236 — UN WORKTREE D'AGENT TERMINÉ CESSE DE PROTÉGER SES BASES ──────────
#
# #1191 a rendu le ramassage des bases automatique, avec un verrou décisif :
# une base est épargnée dès qu'un RÉPERTOIRE DE TRAVAIL VIVANT réclame son nom.
# « Vivant » y voulait dire « le chemin existe encore sur le disque ». C'était
# vrai le jour où on l'a écrit, et c'est devenu faux le jour où les worktrees
# d'agents ont cessé d'être effacés par la session qui les crée : un worktree
# abandonné par une session morte continue d'exister, donc de protéger, donc
# d'interdire le ramassage — pour toujours.
#
# Mesuré la nuit du 2026-09-15 : 1044 bases, 20 Go, 12 % seulement purgeables,
# le disque à 0 octet libre, un run mort en `PG::DiskFull`, 1403
# `InvalidSessionIdError` sur un banc système. Deuxième occurrence du même mode
# de panne (2026-09-10 : 1380 bases, 28 Go). Relevé du 2026-09-16 : 39
# worktrees, dont 8 seulement étaient à la fois entièrement poussés, propres et
# sans processus au cwd ; en supprimant ces 8, le rapport de
# `script/purge_bases_test.rb` tombait de 20 Go à 762 Mo d'orphelines.
#
# La conclusion est mécanique : ramasser les bases sans ramasser les WORKTREES
# ne sert à rien, puisque ce sont les worktrees qui décrètent la protection.
#
# ── LA RÈGLE DE VIVACITÉ RETENUE ─────────────────────────────────────────────
#
# Un worktree est déclaré TERMINÉ — et seulement alors supprimé, ses bases avec
# lui — quand SIX conditions sont vraies EN MÊME TEMPS. Aucune n'est suffisante
# seule ; c'est leur conjonction qui est l'argument. Le croisement est délibéré :
# chaque signal pris isolément a un mode d'erreur connu, et ces modes d'erreur
# ne se recouvrent pas.
#
#   1. CE N'EST PAS LE DÉPÔT PRINCIPAL. Le premier bloc de `git worktree list`
#      est le répertoire de travail principal : il n'est pas supprimable par
#      `git worktree remove`, et c'est là que vit le vrai dépôt. Hors de portée,
#      définitivement.
#
#   2. C'EST UN WORKTREE D'AGENT. Seuls les répertoires jetables PAR
#      CONSTRUCTION sont candidats : chemin sous `.claude/worktrees/`, ou
#      branche `claude/…`. Un worktree qu'un humain a créé à la main n'est
#      JAMAIS ramassé, fût-il propre, poussé et vieux de six mois — parce qu'on
#      ne sait pas ce qu'il représente pour lui. On ne ramasse que ce dont on
#      connaît le cycle de vie.
#
#   3. AUCUNE SESSION N'EST EN VOL. Deux sondes, en union :
#        · le VERROU. Claude Code pose `git worktree lock` sur les worktrees
#          qu'il isole, et la raison du verrou NOMME le processus propriétaire —
#          relevé réel : `claude agent agent-a35… (pid 18394 start Tue Sep 15
#          02:47:21 2026)`. Un verrou dont le pid est VIVANT protège
#          absolument : c'est une session qui travaille en ce moment. Un verrou
#          dont le pid est MORT est une pierre tombale, pas une revendication —
#          il ne protège plus, et on le lève explicitement (`git worktree
#          unlock`) avant de retirer le worktree. Un verrou dont on ne sait pas
#          lire le pid (verrou humain : « clé USB débranchée », « en cours »)
#          protège absolument : on ne devine pas l'intention de quelqu'un.
#        · le CWD. Un processus vivant dont le répertoire courant est dans
#          l'arbre protège absolument, verrou ou pas — `bin/rails test` lancé à
#          la main dans un worktree ne pose aucun verrou. Si `lsof` est
#          indisponible ou muet, on ABANDONNE toute la passe de worktrees
#          plutôt que de conclure « personne » : une sonde aveugle ne prouve
#          pas une absence.
#
#   4. L'ARBRE EST PROPRE. `git status --porcelain` vide. Un fichier modifié ou
#      non suivi est du travail humain potentiellement jamais vu ailleurs.
#
#   5. RIEN N'EST NON POUSSÉ — DEUX QUESTIONS, PAS UNE. C'est LA garantie qui
#      rend tout le reste acceptable : la nuit du 2026-09-15, trois worktrees
#      portaient des commits jamais poussés, dont ~3000 lignes de B4.
#        a) `git log HEAD --not --remotes` vide ⇒ poussé. Ce test compare des
#           SHA, et il a un angle mort connu : une branche squash-mergée puis
#           supprimée sur origin, dont la référence de suivi a été élaguée,
#           ressort « non poussée » alors que son contenu est dans `main`
#           depuis des jours. Mesuré ici le 2026-09-16 : 9 worktrees sur 20
#           étaient dans ce cas. S'arrêter là protégerait pour toujours la
#           moitié des bases que l'incident demande de rendre.
#        b) sinon, `git cherry <amont> HEAD` doit répondre `-` pour TOUS les
#           commits — c'est-à-dire : le diff intégral de chacun est déjà
#           appliqué en amont (comparaison de patch-id, pas de SHA). Ce n'est
#           pas une heuristique ; ce qui se perd alors en retirant le worktree
#           est un message de commit, pas du travail. On exige l'unanimité.
#      Tout le reste PROTÈGE, et c'est le seul biais qu'on accepte : un seul
#      `+`, un commit de fusion non poussé (que `git cherry` ne regarde pas),
#      un amont introuvable, un dépôt sans remote, un `git` muet — le worktree
#      reste. Vérifié le 2026-09-16 : les 11 worktrees réellement porteurs de
#      travail inédit ressortent tous `+`, et restent.
#
#   6. LE DERNIER SIGNE DE VIE DÉPASSE LA FENÊTRE (`TN_PURGE_WORKTREES_HEURES`,
#      12 h). Dernier commit, mtime de l'index, mtime du répertoire : on prend
#      le plus récent des trois. 12 h, parce que la passe ne tourne qu'une fois
#      par 24 h et qu'une nuit d'agent dure au plus six heures : un worktree
#      créé cette nuit ne peut donc pas être ramassé cette nuit, et celui
#      d'hier l'est ce soir. Une date qu'on n'arrive pas à lire PROTÈGE.
#
# ── LE GESTE DE SUPPRESSION : `git worktree remove`, JAMAIS `--force` ────────
#
# `--force` est exactement ce qui détruirait le travail que la règle 4 cherche
# à préserver : il retire un arbre sale sans rien demander. On appelle donc la
# forme nue, et son refus devient un SEPTIÈME verrou — écrit par git, pas par
# nous, et qui relit l'état du disque à l'instant du geste plutôt que celui
# qu'on a mesuré quelques secondes plus tôt. Un refus est noté et le worktree
# reste ; il n'y a aucun cas où l'on insiste.
#
# Le seul geste supplémentaire autorisé est `git worktree unlock`, et seulement
# quand le pid nommé par le verrou est mort (règle 3). Ce n'est pas un
# contournement : c'est honorer la raison du verrou, qui dit « ce pid me
# possède » et dont le pid n'existe plus.
#
#   TN_PURGE_WORKTREES=0            coupe le ramassage des worktrees seul
#   TN_PURGE_WORKTREES_HEURES=48    élargit la fenêtre (défaut : 12)
#   TN_MOTIF_WORKTREE_AGENT=…       remplace le motif de chemin « worktree d'agent »
#
# Tout passe par le journal `~/.terranova-2026/ramassage.log`, et RIEN ne lève :
# un ramassage qui fait échouer une suite de tests est pire que le disque plein.
module BasesDeTest
  module Worktrees
    HEURES_DEFAUT = 12

    # Le chemin d'un worktree jetable. `.claude/worktrees/agent-xxx` est ce que
    # pose l'isolation de Claude Code ; `…-wt-<issue>` est la convention
    # manuelle des worktrees de revue.
    MOTIF_CHEMIN_DEFAUT = %r{/\.claude/worktrees/|/worktrees?/agent[-_]}
    # La branche d'un travail d'agent nocturne (`claude/issue-1236-…`).
    MOTIF_BRANCHE = %r{\Aclaude/}

    # Le verrou posé par Claude Code nomme son processus :
    #   « claude agent agent-a35de… (pid 18394 start Tue Sep 15 02:47:21 2026) »
    MOTIF_PID_VERROU = /\bpid\s+(\d+)\b/

    # L'état d'un worktree, tel que `git worktree list --porcelain` le décrit.
    Etat = Struct.new(:chemin, :branche, :principal, :verrou, :verrouille, keyword_init: true) do
      def agent?(motif_chemin)
        chemin.to_s.match?(motif_chemin) || branche.to_s.match?(MOTIF_BRANCHE)
      end
    end

    # Ce que la passe a décidé d'un worktree, et POURQUOI. Le motif est écrit
    # dans le journal même quand on ne supprime pas : un ramassage qui ne dit
    # pas pourquoi il a épargné quelque chose est un ramassage qu'on ne peut
    # pas déboguer à 3 h du matin.
    Verdict = Struct.new(:chemin, :branche, :ramassable, :motif, :a_deverrouiller, keyword_init: true)

    Rapport = Struct.new(:examines, :candidats, :supprimes, :echecs, :abandon, keyword_init: true) do
      def quelque_chose_a_dire? = supprimes.any? || echecs.any?

      def resume
        morceaux = [ "[worktrees] #{supprimes.size} worktree(s) d'agent terminé(s) retiré(s)" ]
        morceaux << "#{echecs.size} refus (notés dans #{BasesDeTest.fichier_journal})" if echecs.any?
        morceaux.join(" · ")
      end
    end

    def self.actif? = ENV["TN_PURGE_WORKTREES"] != "0"

    def self.heures_de_grace
      Integer(ENV.fetch("TN_PURGE_WORKTREES_HEURES", HEURES_DEFAUT))
    rescue ArgumentError, TypeError
      HEURES_DEFAUT
    end

    def self.motif_chemin
      motif = ENV["TN_MOTIF_WORKTREE_AGENT"]
      motif.present? ? Regexp.new(motif) : MOTIF_CHEMIN_DEFAUT
    rescue RegexpError
      MOTIF_CHEMIN_DEFAUT
    end

    # ── Les sondes ────────────────────────────────────────────────────────────

    # `erreurs: true` ramène stderr dans la sortie : c'est là que git écrit la
    # RAISON d'un refus de `worktree remove`, et cette raison est la seule chose
    # qui rend le refus exploitable dans le journal.
    def self.git(*args, chdir: nil, erreurs: false)
      commande = [ "git" ]
      commande.concat([ "-C", chdir.to_s ]) if chdir
      commande.concat(args.map(&:to_s))
      sortie = IO.popen(commande, err: erreurs ? [ :child, :out ] : File::NULL, &:read)
      [ $?&.success? || false, texte(sortie) ]
    rescue StandardError => e
      [ false, e.message.to_s ]
    end

    # `IO.popen` rend la sortie dans l'encodage externe par défaut, et celui-ci
    # est ASCII-8BIT dès que le shell n'a pas de `LANG` — le cas d'un agent
    # lancé sans terminal. Interpoler un chemin binaire dans un message français
    # lève alors `Encoding::CompatibilityError`… depuis le ramasse-miettes, donc
    # au démarrage de TOUTE suite. Vu à la première exécution réelle : le décor
    # exact du bogue qu'on n'a pas le droit d'avoir ici.
    def self.texte(sortie) = sortie.to_s.dup.force_encoding(Encoding::UTF_8).scrub
    private_class_method :texte

    # `git worktree list --porcelain` : des blocs séparés par une ligne vide.
    # Le PREMIER bloc est toujours le répertoire de travail principal.
    def self.lire(depot)
      ok, sortie = git("worktree", "list", "--porcelain", chdir: depot)
      return [] unless ok

      blocs = sortie.split(/\n{2,}/).reject { |b| b.strip.empty? }
      blocs.each_with_index.filter_map do |bloc, index|
        chemin = bloc[/^worktree (.+)$/, 1]
        next if chemin.nil?

        verrouille = bloc.match?(/^locked(\s|$)/)
        Etat.new(
          chemin: chemin,
          branche: bloc[%r{^branch refs/heads/(.+)$}, 1],
          principal: index.zero?,
          verrou: bloc[/^locked (.+)$/, 1],
          verrouille: verrouille
        )
      end
    end

    # Les répertoires courants de TOUS les processus visibles, en un seul appel.
    # `nil` (et non `[]`) quand la sonde n'a rien pu dire : l'appelant DOIT
    # distinguer « personne » de « je ne sais pas ».
    def self.cwd_occupes
      sortie = texte(IO.popen([ "lsof", "-d", "cwd", "-F", "n", "-w" ], err: File::NULL, &:read))
      chemins = sortie.lines.filter_map { |ligne| ligne.chomp[1..] if ligne.start_with?("n") }
      # Il y a toujours au moins un processus avec un cwd — le nôtre. Une liste
      # vide veut dire que `lsof` n'a rien pu lire, pas que la machine est vide.
      chemins.empty? ? nil : chemins.uniq
    rescue StandardError
      nil
    end

    def self.pid_vivant?(pid)
      return false if pid.nil?

      Process.kill(0, Integer(pid))
      true
    rescue Errno::ESRCH
      false
    rescue Errno::EPERM
      true # le processus existe, il appartient à quelqu'un d'autre
    rescue StandardError
      true # dans le doute, on le déclare vivant : le doute protège
    end

    def self.pid_du_verrou(raison) = raison.to_s[MOTIF_PID_VERROU, 1]

    def self.occupe?(chemin, cwds)
      reel = (File.realpath(chemin) rescue chemin)
      cwds.any? { |cwd| cwd == chemin || cwd == reel || cwd.start_with?("#{chemin}/", "#{reel}/") }
    end

    def self.propre?(chemin)
      ok, sortie = git("status", "--porcelain", "--untracked-files=all", chdir: chemin)
      ok && sortie.strip.empty?
    end

    # Voir la règle 5. Deux questions, dans cet ordre, et la seconde n'existe
    # que parce que la première se trompe d'un côté précis.
    def self.tout_pousse?(chemin)
      ok, sortie = git("log", "--format=%H", "HEAD", "--not", "--remotes", chdir: chemin)
      return false unless ok      # un git muet protège
      return true if sortie.strip.empty?

      deja_applique?(chemin)
    end

    # ── La deuxième chance, et le piège qu'elle désamorce ─────────────────────
    #
    # `--not --remotes` compare des SHA. Une branche squash-mergée puis
    # supprimée sur origin, dont la référence de suivi a été élaguée, garde donc
    # des commits « inconnus des remotes » alors que leur contenu est dans
    # `main` depuis des jours. Mesuré ici le 2026-09-16 : sur 20 worktrees
    # déclarés « non poussés » par le seul test de SHA, 9 étaient dans ce cas.
    # S'arrêter au premier test laisserait donc protégées, pour toujours, la
    # moitié des bases que l'incident demande précisément de rendre.
    #
    # `git cherry` répond à l'autre question — celle qui compte : « le CONTENU
    # de ces commits est-il déjà appliqué en amont ? ». Il compare des
    # patch-id, pas des SHA, et marque `-` ce qui est déjà là, `+` ce qui ne
    # l'est pas. Ce n'est pas une heuristique : un `-` veut dire que le diff
    # intégral de ce commit existe déjà dans `origin/main`. Ce qui se perd en
    # retirant le worktree, alors, c'est un message de commit — pas du travail.
    #
    # On n'accepte QUE l'unanimité, et on protège dans tous les autres cas :
    # un seul `+`, un seul commit de fusion (que `git cherry` ne regarde pas,
    # donc qu'il oublierait pour nous), un amont introuvable, un git muet — et
    # le worktree reste. Vérifié le 2026-09-16 : les 11 worktrees réellement
    # porteurs de travail inédit, dont les ~3000 lignes de B4 (`agent-b4-1184`),
    # sortent tous `+` et restent protégés.
    def self.deja_applique?(chemin)
      amont = branche_amont(chemin)
      return false if amont.nil?

      ok_fusions, fusions = git("log", "--format=%H", "HEAD", "--not", "--remotes", "--merges", chdir: chemin)
      return false unless ok_fusions && fusions.strip.empty?

      ok, sortie = git("cherry", amont, "HEAD", chdir: chemin)
      return false unless ok

      lignes = sortie.lines.map(&:strip).reject(&:empty?)
      lignes.any? && lignes.all? { |ligne| ligne.start_with?("-") }
    end

    # La branche par défaut de la remote, telle que le dépôt la connaît — pas
    # `origin/main` en dur : un dépôt dont la branche par défaut change (ou dont
    # la remote s'appelle autrement) doit faire ÉCHOUER la deuxième chance, donc
    # protéger, plutôt que de comparer à une référence inventée.
    def self.branche_amont(chemin)
      ok, sortie = git("symbolic-ref", "--short", "refs/remotes/origin/HEAD", chdir: chemin)
      return sortie.strip if ok && sortie.strip.present?

      ok, _sortie = git("rev-parse", "--verify", "--quiet", "origin/main", chdir: chemin)
      ok ? "origin/main" : nil
    end

    # Le plus récent des trois signes de vie disponibles. `nil` si aucun n'est
    # lisible — auquel cas la règle 6 protège.
    def self.dernier_signe_de_vie(chemin)
      dates = []
      ok, sortie = git("log", "-1", "--format=%ct", "HEAD", chdir: chemin)
      dates << Time.at(Integer(sortie.strip)) if ok && sortie.strip.match?(/\A\d+\z/)

      _ok_dir, dossier_git = git("rev-parse", "--absolute-git-dir", chdir: chemin)
      index = File.join(dossier_git.strip, "index") unless dossier_git.strip.empty?
      dates << File.mtime(index) if index && File.exist?(index)
      dates << File.mtime(chemin) if File.exist?(chemin)

      dates.max
    rescue StandardError
      nil
    end

    # ── Le jugement ───────────────────────────────────────────────────────────
    #
    # Renvoie un verdict PAR worktree, y compris pour ceux qu'on épargne : c'est
    # ce qui rend la passe relisible.
    # `cwds:` vaut `:auto` pour interroger la machine, une liste pour un banc, et
    # `nil` pour dire « la sonde n'a rien pu me dire » — ce troisième cas est le
    # seul qui compte vraiment, et il ne doit PAS se confondre avec le premier :
    # un défaut qui retomberait sur la vraie sonde ferait passer pour « personne
    # ne travaille ici » un banc qui voulait justement éprouver l'aveuglement.
    def self.juger(depot:, maintenant: Time.now, cwds: :auto, heures: nil, etats: nil)
      cwds = cwd_occupes if cwds == :auto
      raise ArgumentError, "sonde des processus indisponible" if cwds.nil?

      heures ||= heures_de_grace
      motif = motif_chemin
      fenetre = heures * 3600

      (etats || lire(depot)).map do |etat|
        Verdict.new(chemin: etat.chemin, branche: etat.branche, ramassable: false, a_deverrouiller: false)
          .tap { |v| statuer(v, etat, motif, cwds, maintenant, fenetre) }
      end
    end

    # L'ordre des refus est celui du coût : on écarte d'abord ce qui ne coûte
    # rien à décider (chemin, verrou), avant de payer des `git` par worktree.
    def self.statuer(verdict, etat, motif, cwds, maintenant, fenetre)
      pid = pid_du_verrou(etat.verrou)

      return verdict.motif = "répertoire de travail principal" if etat.principal
      return verdict.motif = "pas un worktree d'agent" unless etat.agent?(motif)
      return verdict.motif = "le chemin a déjà disparu" unless Dir.exist?(etat.chemin)

      if etat.verrouille
        return verdict.motif = "verrou sans pid lisible : #{etat.verrou.to_s.strip.presence || '(sans raison)'}" if pid.nil?
        return verdict.motif = "session en vol (verrou, pid #{pid} vivant)" if pid_vivant?(pid)
      end

      return verdict.motif = "session en vol (un processus y a son cwd)" if occupe?(etat.chemin, cwds)
      return verdict.motif = "arbre sale (modifications ou fichiers non suivis)" unless propre?(etat.chemin)
      return verdict.motif = "travail non poussé sur une remote" unless tout_pousse?(etat.chemin)

      signe = dernier_signe_de_vie(etat.chemin)
      return verdict.motif = "dernier signe de vie illisible" if signe.nil?
      return verdict.motif = "actif il y a moins de #{(fenetre / 3600).round} h" if (maintenant - signe) < fenetre

      verdict.ramassable = true
      verdict.a_deverrouiller = etat.verrouille
      verdict.motif = "terminé : propre, entièrement poussé, sans session, inactif depuis " \
                      "#{((maintenant - signe) / 3600).floor} h#{" (verrou d'un pid mort : #{pid})" if etat.verrouille}"
    end
    private_class_method :statuer

    # ── La passe ──────────────────────────────────────────────────────────────
    def self.ramasser(depot:, maintenant: Time.now, heures: nil, cwds: :auto, etats: nil, sec: false)
      return Rapport.new(examines: 0, candidats: [], supprimes: [], echecs: [], abandon: "désactivé (TN_PURGE_WORKTREES=0)") unless actif?

      begin
        verdicts = juger(depot: depot, maintenant: maintenant, cwds: cwds, heures: heures, etats: etats)
      rescue ArgumentError => e
        BasesDeTest.journaliser("worktrees : passe abandonnée — #{e.message}", maintenant: maintenant)
        return Rapport.new(examines: 0, candidats: [], supprimes: [], echecs: [], abandon: e.message)
      end

      candidats = verdicts.select(&:ramassable)
      # À sec (`script/purge_bases_test.rb`) : on juge, on rend le verdict, et
      # on n'écrit RIEN — ni dans le journal, ni sur le disque. Un rapport qu'on
      # relance dix fois ne doit pas remplir le journal de trente-cinq lignes
      # à chaque fois.
      return Rapport.new(examines: verdicts.size, candidats: candidats, supprimes: [], echecs: [], abandon: nil) if sec

      tracer(verdicts, maintenant, heures || heures_de_grace)

      supprimes, echecs = [], []
      candidats.each do |verdict|
        raison = retirer(depot, verdict)
        if raison.nil?
          supprimes << verdict.chemin
          BasesDeTest.journaliser("  worktree retiré : #{verdict.chemin} — #{verdict.motif}", maintenant: maintenant)
        else
          echecs << [ verdict.chemin, raison ]
          BasesDeTest.journaliser("  worktree gardé (git a refusé) : #{verdict.chemin} — #{raison}", maintenant: maintenant)
        end
      end

      # `prune` à chaque passe, et pas seulement après une suppression : il ne
      # retire QUE les fiches administratives de worktrees dont le répertoire
      # n'existe plus (et jamais celles d'un worktree verrouillé). Sans lui,
      # `git worktree list` continue d'annoncer des répertoires disparus — le
      # bruit exact qui a fait croire, le 2026-09-15, que 135 répertoires de
      # travail étaient vivants.
      git("worktree", "prune", chdir: depot)

      Rapport.new(examines: verdicts.size, candidats: candidats, supprimes: supprimes, echecs: echecs, abandon: nil)
    end

    # `remove` NU. Le refus de git est le dernier verrou, et il relit le disque
    # à l'instant du geste — pas l'état qu'on a mesuré dix secondes plus tôt.
    def self.retirer(depot, verdict)
      git("worktree", "unlock", verdict.chemin, chdir: depot) if verdict.a_deverrouiller

      ok, detail = git("worktree", "remove", verdict.chemin, chdir: depot, erreurs: true)
      return nil if ok && !Dir.exist?(verdict.chemin)

      detail.to_s.lines.first.to_s.strip.presence ||
        (ok ? "git a rendu la main mais le répertoire est toujours là" : "git worktree remove a échoué")
    end
    private_class_method :retirer

    def self.tracer(verdicts, maintenant, heures)
      retenus = verdicts.count(&:ramassable)
      BasesDeTest.journaliser(
        "worktrees : #{verdicts.size} examinés, #{retenus} terminés (fenêtre #{heures} h)",
        maintenant: maintenant
      )
      verdicts.reject(&:ramassable).each do |v|
        BasesDeTest.journaliser("  worktree épargné : #{v.chemin} — #{v.motif}", maintenant: maintenant)
      end
    end
    private_class_method :tracer
  end
end
