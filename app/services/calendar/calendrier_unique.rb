module Calendar
  # Calendrier unique (Michael, 2026-12-15) : « Désormais, tous les événements
  # sont dans un calendrier unique. […] Les événements existants ne doivent plus
  # être dans des projets différents. »
  #
  # Réunit dans l'Agenda du hub (le QG) les événements de tous les projets du
  # hub, avec leur série, leurs occurrences, leurs commentaires et leur réunion
  # (`Recording#move_to_project!`). Chaque événement emporte le pôle de son
  # ancien projet (sa couleur et son filtre dans l'agenda), sauf s'il en a déjà
  # un.
  #
  # Ce qui ne bouge PAS :
  #   · les séances d'une session Academy (décision Michael du même soir : les
  #     dates, la frise et les inscriptions de la session en dépendent) ;
  #   · les modèles de projet (leurs événements sont des exemples) ;
  #   · les projets à la corbeille, et les événements à la corbeille d'un projet :
  #     ils restent où on les retrouvera en les restaurant.
  #
  # IDEMPOTENT : l'état de la donnée est le marqueur ; rejoué, il ne trouve plus
  # rien. Le décompte est vérifié avant et après, et une addition fausse lève.
  class CalendrierUnique
    Resultat = Struct.new(:qg, :avant_qg, :a_deplacer, :deplaces, :apres_qg, keyword_init: true)

    def initialize(hub:, actor:)
      @hub = hub
      @actor = actor
    end

    def qg = @qg ||= @hub.ensure_hq!(@actor)

    def projets_sources
      @hub.projects.where.not(kind: %w[hq academy]).where(is_template: false).where.not(status: "trashed")
    end

    # Tous les événements à réunir : séries, occurrences et autonomes, passés compris.
    def a_deplacer
      Recording.where(recordable_type: "ScheduleEntry", bucket_type: "Project", bucket_id: projets_sources.select(:id))
               .where.not(status: "trashed")
    end

    # Par projet : [projet, nombre d'événements], pour la lecture seule.
    def apercu
      compte = a_deplacer.group(:bucket_id).count
      projets_sources.where(id: compte.keys).order(:name).map { |p| [ p, compte[p.id] ] }
    end

    def deplacer!
      raise ArgumentError, "aucun acteur pour porter le déplacement" if @actor.nil?

      avant_qg = compte_qg
      liste = a_deplacer.includes(:recordable, :bucket).to_a
      deplaces = 0
      # La SÉRIE d'abord : elle emporte ses occurrences (`move_to_project!`), qui
      # ne sont alors plus à déplacer. Une occurrence n'est déplacée seule que si
      # sa règle est restée ailleurs (à la corbeille) : elle s'en détache.
      liste.sort_by { |r| [ r.recordable.series? ? 0 : 1, r.id ] }.each do |recording|
        recording.reload
        next if recording.bucket_id == qg.id

        poser_le_pole!(recording)
        if recording.movable?
          Recording.transaction { recording.move_to_project!(qg, actor: @actor) }
        else
          Rails.logger.warn("[calendrier_unique] ##{recording.id} n'est pas déplaçable (parent #{recording.parent_id})")
          next
        end
        deplaces += 1
      end

      apres_qg = compte_qg
      restants = a_deplacer.count
      raise "décompte faux : #{restants} événement(s) restent hors du QG" if restants.positive? && liste.all?(&:movable?)
      raise "décompte faux : #{apres_qg} dans le QG, au moins #{avant_qg + deplaces} attendus" if apres_qg < avant_qg + deplaces

      Resultat.new(qg: qg, avant_qg: avant_qg, a_deplacer: liste.size, deplaces: deplaces, apres_qg: apres_qg)
    end

    private

    def compte_qg = Recording.where(recordable_type: "ScheduleEntry", bucket: qg).where.not(status: "trashed").count

    # Le pôle de l'ancien projet, posé sur l'événement (et sur les occurrences
    # d'une série) quand il n'en a pas encore : un pôle éteint ou d'un autre hub
    # n'est jamais recopié (l'événement reste Transversal, comme avant).
    def poser_le_pole!(recording)
      entry = recording.recordable
      pole = recording.bucket.pole
      return unless pole&.enabled? && pole.hub_id == @hub.id

      entry.update_columns(pole_id: pole.id) if entry.pole_id.nil?
      entry.series_instances.where(pole_id: nil).update_all(pole_id: pole.id) if entry.series?
    end
  end
end
