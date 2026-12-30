module Calendar
  # #880 — remettre les événements d'un calendrier orphelin dans le QG du hub.
  #
  # Michael, 2026-08-24 : « les événements de "Calendrier Semisto" devraient
  # maintenant se trouver dans le projet HQ ». Ce projet n'a AUCUN membre — or
  # les candidats organisateurs d'un événement se prennent parmi les membres du
  # projet porteur. Un événement qui vit là n'a donc personne à qui confier son
  # organisation. Le correctif GÉNÉRIQUE de ce cul-de-sac est #876 ; ceci en est
  # l'autre moitié : remettre les événements là où ils ont un public.
  #
  # ── CE QUE CETTE CLASSE NE FAIT PAS ────────────────────────────────────────
  # Elle ne réécrit AUCUNE date. Le déplacement change le `bucket_id` d'un
  # recording, pas les colonnes de son recordable : `starts_at` et `ends_at`
  # sont des `timestamp` en base, lus et rendus dans le fuseau du hub. Un
  # conteneur qui tourne en UTC ne peut donc pas décaler un événement — il n'y a
  # aucune conversion à faire, et c'est précisément pour ça qu'on n'en fait pas.
  # Le test le prouve plutôt que de le supposer.
  #
  # ── IDEMPOTENCE ────────────────────────────────────────────────────────────
  # Le geste est « déplacer ce qui est encore là ». Rejouée, la tâche ne trouve
  # plus rien à déplacer et ne crée rien : le décompte du second passage est
  # identique à celui du premier. Il n'y a pas de marqueur à poser — l'état de
  # la donnée EST le marqueur.
  class HqConsolidation
    Resultat = Struct.new(:source, :cible, :avant_source, :avant_cible, :deplaces,
                          :restants, :apres_cible, :corbeille, keyword_init: true) do
      def to_h = super.transform_values { |v| v.respond_to?(:name) ? v.name : v }
    end

    def initialize(hub:, source_name: "Calendrier Semisto", actor: nil, trash_source: true)
      @hub = hub
      @source_name = source_name
      @actor = actor || hub.memberships.find_by(role: "admin")&.user || hub.users.where(kind: "human").first
      @trash_source = trash_source
    end

    # Rend `nil` quand il n'y a rien à faire (projet source absent) : rejouer une
    # tâche déjà passée n'est pas une erreur, c'est le cas normal.
    def call
      source = @hub.projects.find_by(name: @source_name)
      return nil if source.nil?

      target = @hub.ensure_hq!(@actor)
      raise ArgumentError, "aucun acteur pour porter le déplacement" if @actor.nil?
      raise ArgumentError, "la source et la cible sont le même projet" if source.id == target.id

      before_source = compte(source)
      before_target = compte(target)

      moved = deplacer!(source, target)

      remaining = compte(source)
      after = compte(target)

      # ── LE DÉCOMPTE À DOUBLE SOURCE ────────────────────────────────────────
      # Un déplacement de données de production ne se prouve PAS par l'absence
      # d'erreur. On compte avant, on compte après, et on refuse le résultat si
      # l'addition ne tombe pas juste. Une exception ici vaut mieux qu'un
      # calendrier amputé qu'on découvrirait trois semaines plus tard.
      expected = before_source + before_target
      raise "décompte faux : #{after} dans le QG, #{expected} attendus (#{remaining} restants dans la source)" \
        if after != expected || remaining != 0

      trash = @trash_source && moved >= 0 ? mettre_a_la_corbeille!(source) : false

      Resultat.new(source: source, cible: target, avant_source: before_source, avant_cible: before_target,
                   deplaces: moved, restants: remaining, apres_cible: after, corbeille: trash)
    end

    private

    # TOUS les événements du projet : passés compris, et les trois rôles de
    # récurrence — `standalone`, `series` ET `instance`. Compter (ou déplacer)
    # les seuls autonomes laisserait les occurrences d'une série derrière, dans
    # un projet à la corbeille : le cas qui casse en silence.
    def entrees(project)
      project.recordings.where(recordable_type: "ScheduleEntry")
    end

    def compte(project) = entrees(project).count

    def deplacer!(source, target)
      # La SÉRIE d'abord, ses occurrences ensuite : les deux vivent alors dans le
      # même projet à tout instant intermédiaire, et un plantage au milieu ne
      # laisse jamais une occurrence orpheline de sa règle.
      ordered = entrees(source).includes(:recordable).to_a.sort_by do |r|
        [ r.recordable.recurrence_role == "series" ? 0 : 1, r.id ]
      end

      ordered.count do |recording|
        recording.move_to_project!(target, actor: @actor)
        true
      end
    end

    # À la CORBEILLE, pas détruit : le geste reste réversible depuis la corbeille
    # du hub. Un projet dont on vient de sortir tout le contenu n'est pas un
    # projet qu'on efface.
    def mettre_a_la_corbeille!(source)
      return false if source.trashed?

      # `Project#trash!` et non un `update!` maison : c'est lui qui porte le
      # garde-fou du QG (#731 — le QG ne se jette pas). Écrire le statut à la
      # main contournerait précisément la protection qu'on veut garder.
      source.trash!
      true
    end
  end
end
