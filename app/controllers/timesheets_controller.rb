class TimesheetsController < ApplicationController
  include TimesheetTray
  before_action :require_hub

  # Deux appelants, un seul chemin d'écriture : le formulaire du Reporting d'un
  # projet (qui redirige, comme avant) et le PANNEAU de la barre du bas (#770,
  # qui ne quitte pas la page). C'est la présence du frame du tray qui distingue
  # les deux — pas un paramètre caché, pas une seconde action.
  def create
    # La saisie se construit AVANT les gardes : quand l'une refuse, le panneau se
    # repeuple d'elle (`rendre_le_panneau` lit `@timesheet`). La construire après
    # — comme avant — faisait revenir un formulaire VIERGE sur un projet archivé
    # ou sans suivi, alors qu'on gardait tout pour des heures à zéro. Rien n'est
    # écrit ici : `new`, pas `create`.
    p = timesheet_params
    facturable = p[:billable] != "0"
    @timesheet = Timesheet.new(user: Current.user, worked_on: p[:worked_on], hours: p[:hours],
                               billable: facturable, description: p[:description], phase: p[:phase],
                               kilometers: p[:kilometers].presence || 0,
                               beyond_package: hors_forfait?(p, facturable))

    # Pas de projet présélectionné dans le panneau (Michael, 2026-09-06) : l'invite
    # soumet une valeur VIDE, et `find("")` ferait un 404 là où l'on attend un
    # message sous le champ. Le `required` du select natif n'est pas une garde —
    # avec `select-search`, c'est un bouton qu'on clique, pas le select.
    return refuser(nil, t("flash.timesheets.projet_manquant")) if params[:project_id].blank?

    # `accessible_projects` et non `current_hub.projects` : le hub seul ne suffit
    # pas — un projet `invite_only` du hub où je ne suis pas invité n'est pas
    # pointable. Un id forcé sur un projet inaccessible (ou d'un autre hub) lève
    # RecordNotFound, donc 404, avant toute écriture.
    project = accessible_projects.find(params[:project_id])
    # #112 — time tracking must be enabled on the project to log time. Un
    # projet ARCHIVÉ (ou à la corbeille) ne se pointe plus : le sélecteur ne le
    # propose plus depuis 2026-08-21 — mais un `<select>` n'est pas une garde.
    # Les deux refus vivent au modèle (`Timesheet.refus_de_pointage`), lus aussi
    # par l'API.
    if (refus = Timesheet.refus_de_pointage(project))
      return refuser(project, t("flash.timesheets.#{refus}"))
    end

    # La validation AVANT la compose : `Recording.compose!` lève sur un
    # recordable invalide, et une exception dans un panneau de 320 px donne une
    # page d'erreur là où l'on attendait un message sous le champ.
    unless @timesheet.valid?
      return refuser(project, @timesheet.errors.full_messages.to_sentence.presence || t("flash.timesheets.invalide"))
    end


    # #1140 — un SEUL chemin d'écriture, partagé avec le pointage collectif d'une
    # réunion : `Timesheet.compose_for!` (compose + titre « Nom — N h »).
    Timesheet.compose_for!(project: project, creator: Current.user, sheet: @timesheet)

    return rendre_le_panneau if depuis_le_panneau?
    redirect_to project_reporting_path(project), notice: t("flash.timesheets.saved")
  end

  # #770 — l'édition d'une ligne. Elle n'existait NULLE PART avant : `create`
  # était la seule action, et une heure mal pointée se corrigeait en la
  # supprimant. `:id` est l'id du RECORDING (cf. routes).
  def edit
    @recording = mine!
    @timesheet = @recording.recordable
    # ISC-1460 — D'OÙ L'ON VIENT : l'événement, résolu (cf. `retour_evenement`).
    @retour = retour_evenement
    # « Modifier mes heures » est l'écran React (`/app/timesheets/:id/edit`), pour MA ligne (`mine!`) : le retour est
    # l'événement que la garde vient de résoudre dans le hub, jamais la valeur de la requête. La prise d'identité
    # (l'écran React ne s'ouvre pas au nom de quelqu'un d'autre) et `?ancienne=1` gardent la page v1.
    return if params[:ancienne].blank? && !impersonating? && redirige_vers_react(id: @recording.id, retour: @retour&.id)
  end

  def update
    @recording = mine!
    @timesheet = @recording.recordable
    p = timesheet_params

    facturable = p[:billable] != "0"
    attributs = { worked_on: p[:worked_on], hours: p[:hours], billable: facturable,
                  description: p[:description], phase: p[:phase],
                  beyond_package: hors_forfait?(p, facturable),
                  # #749 — le verrou des kilomètres d'une ligne déjà remboursée
                  # vit au modèle (`Timesheet#corriger`).
                  kilometers: p[:kilometers].presence || 0 }

    # Résolu AVANT l'écriture : le formulaire repeuplé par un refus doit garder
    # son retour, sinon une validation ratée perd le fil aussi sûrement qu'une
    # redirection au mauvais endroit.
    @retour = retour_evenement

    if @timesheet.corriger(attributs)
      # ISC-1460 — on rend la main À L'ÉCRAN D'OÙ L'ON VIENT. Corriger une ligne
      # depuis la fiche d'un événement et atterrir dans « Mes heures », c'est
      # perdre le fil du ménage en cours : on revenait sur la fiche à la main, à
      # chaque ligne. Repli sur « Mes heures » dès que la cible ne se résout pas.
      redirect_to(@retour ? schedule_entry_path(@retour) : my_timesheets_path,
                  notice: t("flash.timesheets.updated"))
    else
      flash.now[:alert] = @timesheet.errors.full_messages.to_sentence
      render :edit, status: :unprocessable_entity
    end
  end

  private

  # Ses PROPRES heures, et rien d'autre. `visible_recording!` porte déjà la
  # visibilité et l'isolation de hub ; la propriété se vérifie ici. Un 404 et non
  # un 403 : l'existence d'une ligne qui ne m'appartient pas ne me regarde pas.
  def mine!
    recording = visible_recording!("Timesheet", params[:id])
    raise ActiveRecord::RecordNotFound unless recording.recordable&.user_id == Current.user.id
    recording
  end

  # ISC-1460 — LA CIBLE DU RETOUR, résolue et non crue sur parole. Le paramètre
  # porte un ID de recording, JAMAIS un chemin : un chemin soumis est une
  # redirection ouverte, et « valider un chemin » est un jeu qu'on perd. L'id
  # passe par `visible_recording!` — la même porte que l'écran lui-même, hub,
  # visibilité et outil éteint compris — et tout ce qui ne se résout pas
  # retombe sur « Mes heures » sans le dire.
  def retour_evenement
    return @retour_evenement if defined?(@retour_evenement)

    id = params[:retour].presence
    @retour_evenement =
      begin
        id && visible_recording!("ScheduleEntry", id)
      rescue ActiveRecord::RecordNotFound
        nil
      end
  end

  def timesheet_params
    params.require(:timesheet).permit(:worked_on, :hours, :billable, :description, :phase, :kilometers,
                                      :beyond_package)
  end

  # ISC-1235/1236 (#1242) — LE PASSAGE AU SEMOS REMET LA CASE À FAUX, côté
  # serveur et pas seulement à l'écran. Stimulus la décoche en la masquant, mais
  # une case masquée n'est pas une garde : sans JS (ou sur un POST forgé), la
  # valeur cochée arriverait avec `billable=0` et se ferait refuser par
  # l'invariant — un 422 là où l'utilisateur a simplement changé d'avis. On ne
  # LIT la case que si « Facturable » est retenu ; le refus du modèle reste pour
  # les chemins qui, eux, se contredisent vraiment (l'API).
  def hors_forfait?(p, facturable) = facturable && ActiveModel::Type::Boolean.new.cast(p[:beyond_package]).present?

  # Le panneau se reconnaît à son frame Turbo : la requête vient de
  # `tray-timesheets`, donc la réponse doit le remplacer. Aucun paramètre à
  # inventer — le navigateur le dit déjà dans son en-tête.
  def depuis_le_panneau? = request.headers["Turbo-Frame"] == "tray-timesheets"

  # Un refus : dans le panneau, on RE-REND le panneau avec l'erreur ET la saisie
  # intacte — retaper quatre champs parce qu'on a oublié les heures est le genre
  # de punition qui fait renoncer à pointer. Ailleurs, la redirection d'avant,
  # inchangée. Pas de `flash.now` : le panneau se rend `layout: false`, il n'a
  # pas de zone de flash — l'erreur voyage dans la vue, là où on la lira.
  def refuser(project, message)
    # Hors panneau, le projet vient du segment d'URL — il est toujours là. SANS
    # projet (le panneau soumis sans JS ni Turbo, invite comprise), c'est vers
    # « Mes heures » qu'on revient : il n'y a pas de Reporting à montrer.
    unless depuis_le_panneau?
      return redirect_to(project ? project_reporting_path(project) : my_timesheets_path, alert: message)
    end

    @erreur = message
    @selected_project_id = project&.id
    rendre_le_panneau(status: :unprocessable_entity)
  end

  # Le panneau re-rendu après écriture : mêmes données (TimesheetTray) et MÊME
  # vue que `my_timesheets#tray`. La liste du panneau après une saisie et celle
  # à l'ouverture sont ainsi le même écran, pas deux qui se ressemblent.
  #
  # `@saisie` : le formulaire se repeuple d'elle quand elle existe (un refus), et
  # repart vierge — date à aujourd'hui — quand elle est nil (une réussite).
  def rendre_le_panneau(status: :ok)
    @saisie = @timesheet unless status == :ok
    # #883 — la CONFIRMATION. Le panneau se vidait sans rien dire : impossible de
    # savoir si l'on venait de pointer ou de perdre sa saisie. Elle n'est posée
    # qu'en cas de réussite — un refus a déjà son message, et les deux ensemble
    # se contrediraient.
    @confirmation = t("ui.tray_timesheet_saved") if status == :ok
    # #883 — plus de `tray_recent` : le panneau n'affiche plus de liste. Garder la
    # requête « au cas où » serait une requête morte qui a l'air vivante.
    @projects = trackable_projects_grouped
    @today = todays_timesheets
    render "my_timesheets/tray", layout: false, status: status
  end
end
