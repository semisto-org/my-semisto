module ScheduleEntries
  # #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS, depuis la page de la
  # réunion. Michael, 2026-09-06 : « l'organisateur de la réunion doit pouvoir
  # ajouter les timesheets depuis une modale qui lui permet de cocher qui est
  # concerné, définir la durée manuellement, spécifier les KM pour chacun et une
  # note, qui par défaut vaudra le nom de la réunion mais pourra être changée ».
  #
  # Deux actions, et pas une de plus : `new` monte la modale, `create` envoie
  # le lot. DEUX MODES depuis ISC-1449, décidés par le modèle : tant qu'aucune
  # ligne n'existe pour cette réunion, on POINTE (un lot neuf) ; dès qu'il en
  # existe, on CORRIGE — la modale se rouvre prégarnie des lignes, et l'envoi
  # met à jour, ajoute ou met à la corbeille. Le premier CA mené avec le
  # gestionnaire a montré pourquoi « modifier le lot après coup n'existe pas »
  # ne tenait pas : Michael avait tapé « 2 » dans chaque champ km en croyant
  # saisir des heures, et il n'y avait aucun moyen de rouvrir le lot.
  #
  # Les gardes vivent AU MODÈLE (`ScheduleEntry#compose_group_timesheets!` et
  # `#update_group_timesheets!`) — qui organise, quand, et le suivi du temps du
  # projet. Ce contrôleur ne fait que les TRADUIRE en écran : un 404 pour ce
  # qui ne se montre pas, un 422 qui rend la modale ouverte et la saisie
  # intacte pour ce qui se corrige.
  class GroupTimesheetsController < ApplicationController
    before_action :require_hub
    before_action :set_entry
    before_action :garder_le_geste

    def new
      @description = @entry.group_timesheet_default_note
      @hours = @entry.group_timesheet_hours
      @checked_ids = @entry.group_timesheet_default_ids.to_set
      @kilometers = {}
      @billable = {}
      # ISC-1237 (#1242) — personne n'est hors forfait par défaut : le
      # hors-forfait est l'exception qu'on déclare, jamais l'état normal.
      @beyond_package = {}
      pregarnir_depuis_les_lignes if correction?
    end

    def create
      # PAS de troncature ici : une note rognée en silence est une note qu'on
      # croit avoir écrite. Le champ borne déjà la frappe (`maxlength`), le
      # modèle borne l'écriture (`Timesheet::NOTE_MAX`), et un envoi forgé
      # trop long repart en 422 avec sa phrase — pas en 200 amputé.
      @description = params[:description].to_s.strip
      @hours = params[:hours].to_s.strip
      lignes = lignes_saisies
      @checked_ids = lignes.map { |l| l[:user_id] }.to_set
      # Kilomètres et nature relus pour TOUT LE MONDE, décochés compris : un
      # refus ne doit pas effacer les 18 km qu'on venait de taper sous prétexte
      # qu'on a décoché quelqu'un d'autre.
      @kilometers = saisie_par_personne { |champs| champs["kilometers"] }
      @billable = saisie_par_personne { |champs| champs["billable"].to_s != "0" }
      @beyond_package = saisie_par_personne { |champs| hors_forfait?(champs) }

      # Les deux refus qui se disent AVANT d'écrire : sans durée et sans
      # personne, il n'y a pas de geste — et un 422 muet ferait croire à une
      # panne. Le modèle les refuse aussi (c'est lui la garde) ; ici on veut la
      # PHRASE, sous le champ, avec la saisie encore là.
      return refuser(t("meeting_timesheets.erreur_duree")) if @hours.to_f <= 0
      return refuser(t("meeting_timesheets.erreur_personne")) if lignes.empty?

      if correction?
        bilan = @entry.update_group_timesheets!(by: Current.user, hours: @hours,
                                                description: @description, people: lignes)
        confirmer(phrase_de_correction(bilan))
      else
        recordings = @entry.compose_group_timesheets!(by: Current.user, hours: @hours,
                                                      description: @description, people: lignes)
        confirmer(t("meeting_timesheets.confirmation", count: recordings.size))
      end
    rescue ScheduleEntry::TimeTrackingDisabledError
      refuser(t("flash.timesheets.disabled"))
    rescue ScheduleEntry::GroupTimesheetError, ActiveRecord::RecordInvalid => e
      refuser(message_de(e))
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
      @project = @recording.bucket
    end

    # Un 404, pas un 403 : à qui n'organise pas — ou sur une réunion qui n'est
    # pas encore derrière nous — ce geste n'existe simplement pas, et le bouton
    # ne se rend pas non plus. Nova en est exclue par `organized_by?` (elle n'est
    # jamais désignable) ; la re-nommer ici serait une seconde règle à tenir.
    def garder_le_geste
      raise ActiveRecord::RecordNotFound unless @entry.group_timesheets_available?
      # Le lot de tout le monde : organisateurs et admins du hub (2026-12-17).
      # Le pointage de sa seule ligne par un participant passe par l'écran React.
      raise ActiveRecord::RecordNotFound unless @entry.group_timesheets_composable_by?(Current.user)
    end

    # ISC-1449 — les lignes DE CETTE RÉUNION (par `schedule_entry_id`, repli
    # (projet, jour, titre) pour celles d'avant la colonne), UNE par personne :
    # la première, comme le modèle. Lues une fois par requête — `new` s'en sert
    # pour prégarnir, `create` pour choisir le geste, la vue pour le dire.
    def lignes_existantes
      @lignes_existantes ||= @entry.group_timesheets_logged.to_a.uniq(&:user_id)
    end

    def correction? = lignes_existantes.any?
    helper_method :correction?

    # Les personnes qui ont déjà leur ligne sur cette réunion — la modale les
    # marque, et en mode correction les coche.
    def deja_pointes
      @deja_pointes ||= lignes_existantes.map(&:user_id).to_set
    end
    helper_method :deja_pointes

    # ISC-1449 — LA MODALE PRÉGARNIE : cochés = les personnes déjà pointées ;
    # durée = celle des lignes si elles sont toutes égales, VIDE sinon (deux
    # durées différentes, c'est une décision à reprendre, pas une moyenne à
    # inventer) ; même règle pour la note ; km, nature et hors forfait par
    # personne, tels qu'ils sont en base.
    def pregarnir_depuis_les_lignes
      lignes = lignes_existantes
      @checked_ids = deja_pointes
      heures = lignes.map(&:hours).uniq
      @hours = heures.one? ? heures.first.to_f : nil
      notes = lignes.map { |l| l.description.to_s }.uniq
      @description = notes.first if notes.one?
      # Zéro km se montre comme le placeholder « 0 », pas comme une valeur
      # qu'on aurait tapée.
      @kilometers = lignes.to_h { |l| [ l.user_id, l.kilometers.nonzero? ] }
      @billable = lignes.to_h { |l| [ l.user_id, l.billable? ] }
      @beyond_package = lignes.to_h { |l| [ l.user_id, l.beyond_package? ] }
    end

    # « 3 lignes mises à jour, 1 ajoutée, 1 mise à la corbeille. » — seulement
    # les gestes qui ont eu lieu, et le mot « ligne » porté par le premier.
    def phrase_de_correction(bilan)
      segments = [ [ :mises_a_jour, bilan[:updated].size ], [ :ajoutees, bilan[:created].size ],
                   [ :corbeille, bilan[:trashed].size ] ].reject { |_, n| n.zero? }
      phrases = segments.each_with_index.map do |(cle, n), rang|
        t("meeting_timesheets.corrigees.#{cle}#{'_ligne' if rang.zero? && cle != :mises_a_jour}", count: n)
      end
      "#{phrases.join(', ')}."
    end

    # La saisie, normalisée pour le modèle : une entrée par personne COCHÉE,
    # bornée aux personnes que la modale proposait. Un id forgé n'entre pas —
    # et le modèle le refuserait de toute façon (bornage au hub).
    def lignes_saisies
      proposees = @entry.group_timesheet_people.map(&:id).to_set
      people_params.filter_map do |id, champs|
        id = id.to_i
        next unless proposees.include?(id)
        next unless champs["selected"].to_s == "1"

        { user_id: id, kilometers: champs["kilometers"].presence || 0,
          billable: champs["billable"].to_s != "0",
          beyond_package: hors_forfait?(champs) }
      end
    end

    # ISC-1237 (#1242) — la case n'est LUE que si « Facturable » est retenu pour
    # cette personne-là. Même raison qu'au tiroir : Stimulus la décoche en la
    # masquant, mais une case masquée n'est pas une garde — sans JS, la valeur
    # cochée arriverait avec un segment Semos et ferait refuser TOUT le lot
    # (le geste est transactionnel) pour un changement d'avis.
    def hors_forfait?(champs)
      champs["billable"].to_s != "0" && champs["beyond_package"].to_s == "1"
    end

    # Un réglage par personne, relu de la saisie brute — cochée ou non.
    def saisie_par_personne
      people_params.to_h { |id, champs| [ id.to_i, yield(champs) ] }
    end

    # La grappe `people[<id>][…]` telle qu'elle arrive, en Hash nu. `permit!`
    # serait un contresens ici : les clés sont des IDS d'utilisateurs, pas des
    # noms de champs — rien n'est affecté en masse, chaque valeur est relue et
    # recomposée à la main juste au-dessus.
    def people_params
      brut = params[:people]
      brut.respond_to?(:to_unsafe_h) ? brut.to_unsafe_h : {}
    end

    def message_de(erreur)
      return erreur.record.errors.full_messages.to_sentence.presence || t("flash.timesheets.invalide") if erreur.is_a?(ActiveRecord::RecordInvalid)

      t("flash.timesheets.invalide")
    end

    # Un refus : la modale RESTE OUVERTE, avec le message et la saisie intacte.
    # Même patron que le tiroir (#883) — retaper six lignes parce qu'on a oublié
    # la durée est le genre de punition qui fait renoncer à pointer.
    def refuser(message)
      @erreur = message
      render :new, status: :unprocessable_content
    end

    # Une réussite : la modale se ferme (sa frame se vide, le `<dialog>` quitte
    # le DOM) et la page dit ce qui vient d'arriver. La confirmation vit SUR la
    # page et pas dans un flash : on ne recharge rien, il n'y a donc pas de
    # prochaine page où la lire. Le bouton de la page est REMPLACÉ dans le même
    # souffle (ISC-1449) : après un premier pointage, il dit « Corriger ».
    def confirmer(message)
      render turbo_stream: [
        turbo_stream.update(ActionView::RecordIdentifier.dom_id(@entry, :group_timesheets), ""),
        turbo_stream.replace(ActionView::RecordIdentifier.dom_id(@entry, :group_timesheets_open),
                             partial: "schedule_entries/group_timesheets/bouton",
                             locals: { entry: @entry, recording: @recording }),
        turbo_stream.update(ActionView::RecordIdentifier.dom_id(@entry, :group_timesheets_flash),
                            partial: "schedule_entries/group_timesheets/confirmation",
                            locals: { message: message }),
        # Retour Michael (2026-10-26) — les heures vivent sur la ligne de chaque
        # participant : la section se redessine avec ce qui vient d'être pointé.
        turbo_stream.update(ActionView::RecordIdentifier.dom_id(@entry, :participants_stream),
                            partial: "schedule_entries/participants_stream",
                            locals: { entry: @entry })
      ]
    end
  end
end
