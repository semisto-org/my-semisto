class MyTimesheetsController < ApplicationController
  include TimesheetTray
  before_action :require_hub

  # #747 — les plages proposées. Le libellé vit en i18n, la borne ici : un preset
  # est une DATE de début, « aujourd'hui » étant toujours la fin.
  PRESETS = {
    "month" => ->(today) { today.beginning_of_month },
    "quarter" => ->(today) { today.beginning_of_quarter },
    "year" => ->(today) { today.beginning_of_year },
    "all" => ->(_today) { nil } # nil = depuis toujours
  }.freeze

  DEFAULT_PRESET = "year"

  # Les champs qu'on édite depuis la cellule. Le projet n'y est pas : déplacer une
  # ligne est un geste d'admin, journalisé (#1647).
  CHAMPS_EN_LIGNE = %w[worked_on hours nature phase kilometers description].freeze

  # La nature se lit en TROIS valeurs (#1242) et s'écrit de même : une seule
  # liste plutôt que deux cases, si bien qu'un « hors forfait bénévole » ne peut
  # même pas se demander.
  NATURES = {
    "facturable" => { billable: true, beyond_package: false },
    "hors_forfait" => { billable: true, beyond_package: true },
    "benevole" => { billable: false, beyond_package: false }
  }.freeze

  def index
    resolve_range
    charger
    respond_to do |format|
      format.html
      # 1163 — export CSV des timesheets (parité Basecamp), borné à la plage
      # choisie : un export qui ignore le filtre à l'écran est un piège.
      format.csv { send_data timesheets_csv, filename: "timesheets-#{@from}-#{@to}.csv", type: "text/csv" }
    end
  end

  # #770 — LE PANNEAU de la barre du bas. Sixième frère des cinq trays : on
  # pointe ses heures sans quitter ce qu'on est en train de faire.
  #
  # UNE chose : de quoi SAISIR (les projets pointables). Pas de liste, pas de
  # plage, pas de ratio, pas d'export — ils vivent sur `/my/timesheets`, à un
  # clic derrière « Voir tout » (#883). La requête vit dans `TimesheetTray`,
  # partagé avec `timesheets#create` qui re-rend le même panneau après une saisie.
  def tray
    # #883 — le panneau ne porte plus que le formulaire (demande Michael du
    # 2026-08-24). La relecture vit sur `/my/timesheets`, derrière « Voir tout ».
    @projects = trackable_projects_grouped
    @today = todays_timesheets
    render layout: false
  end

  # Demande Michael du 2026-10-24 — la liste des heures « façon Airtable » : UN
  # champ à la fois, depuis la cellule (`cellule_controller`, le même que les
  # listes de l'Administratif, #1599).
  #
  #   PATCH /my/timesheets/:id/field  (field, value, from, to, preset)
  #
  # L'écriture passe par `Timesheet#corriger`, comme l'écran « Modifier » : mêmes
  # validations, même verrou des kilomètres remboursés, même titre recalculé. La
  # réponse rend le résumé (par projet + ratio) ET la liste : une date déplace la
  # ligne d'un mois à l'autre, des heures changent les sous-totaux — remplacer la
  # seule rangée laisserait des chiffres faux juste au-dessus.
  def champ
    recording = mine!
    sheet = recording.recordable
    field = params[:field].to_s
    return head :unprocessable_entity unless CHAMPS_EN_LIGNE.include?(field)
    return head :unprocessable_entity if field == "nature" && !NATURES.key?(params[:value].to_s)

    resolve_range
    if sheet.corriger(attributs_en_ligne(sheet, field, params[:value]))
      rendre_en_ligne(enregistre: { id: recording.id, field: field })
    else
      message = message_en_ligne(sheet, field)
      rendre_en_ligne(erreur: { id: recording.id, field: field, message: message, valeur: params[:value] },
                      status: :unprocessable_entity)
    end
  end

  private

  def charger
    # Une seule source de calcul pour les trois écrans (#747) : « Mes heures », le
    # Reporting et le profil lisent le MÊME objet. Deux implémentations du même
    # chiffre finissent toujours par ne plus dire la même chose.
    #
    # La règle #112 (suivi du temps désactivé sur un projet) vit désormais DANS la
    # requête — elle était appliquée ici et nulle part ailleurs.
    @query = Reports::TimesheetQuery.new(
      user: Current.user, hub: current_hub, from: @from, to: @to, person: Current.user, tracked_only: true
    )
    @recordings = @query.entries.map { |e| e[:sheet] }
                        .sort_by(&:worked_on).reverse
    @total_hours = @query.total_hours
    # Demande Michael du 2026-10-23 — le résumé PAR PROJET, en tête : c'est la
    # question qu'un designer freelance vient poser (« combien sur ce chantier,
    # dont combien facturable, dont combien hors forfait ? »). Le lien vers le
    # Reporting ne s'offre que là où la porte s'ouvrirait (`readable_in_hub`).
    @by_project = @query.by_project
    @reporting_ids = Project.readable_in_hub(Current.user, current_hub)
                            .where(id: @by_project.map { |row| row.subject.id }).pluck(:id).to_set
  end

  # Ses PROPRES heures, et rien d'autre — la même garde que `timesheets#edit`.
  # Un 404 et non un 403 : une ligne qui ne m'appartient pas ne me regarde pas.
  def mine!
    recording = visible_recording!("Timesheet", params[:id])
    raise ActiveRecord::RecordNotFound unless recording.recordable&.user_id == Current.user.id
    recording
  end

  def attributs_en_ligne(sheet, field, brut)
    case field
    when "worked_on" then { worked_on: date_en_ligne(brut) }
    # La virgule est la décimale qu'on tape en Belgique : « 1,5 » vaut 1.5.
    when "hours" then { hours: brut.to_s.strip.tr(",", ".") }
    when "nature" then NATURES.fetch(brut.to_s)
    when "kilometers" then { kilometers: brut.to_s.strip.presence || 0 }
    else { field.to_sym => brut.to_s.strip }
    end
  end

  # Le libellé de la COLONNE (« Heures : doit être supérieur à 0 »), pas le nom
  # anglais de l'attribut ; une erreur portée ailleurs garde son message complet.
  def message_en_ligne(sheet, field)
    propres = sheet.errors.messages_for(field.to_sym)
    return sheet.errors.full_messages.to_sentence if propres.empty?

    "#{t("ui.mes_heures_champs.#{field}")} : #{propres.to_sentence}"
  end

  # Une date illisible devient `nil`, que la validation de présence refuse avec
  # sa phrase — plutôt qu'une exception.
  def date_en_ligne(brut) = parse_date(brut)

  def rendre_en_ligne(status: :ok, **etat)
    charger
    flux = [
      turbo_stream.replace("mes-heures-resume", partial: "my_timesheets/resume"),
      turbo_stream.replace("mes-heures-detail", partial: "my_timesheets/detail", locals: etat)
    ]
    flux << turbo_stream.update("liste-annonce", t("ui.mes_heures_enregistre")) if etat[:enregistre]
    render turbo_stream: flux, status: status
  end

  # La plage : un preset, ou deux dates libres. Les dates libres priment — on les
  # a tapées exprès. L'URL les porte toutes les deux, donc l'écran est
  # partageable et rechargeable.
  def resolve_range
    @to = parse_date(params[:to]) || Date.current
    libre = parse_date(params[:from])
    @preset = PRESETS.key?(params[:preset]) ? params[:preset] : (libre ? nil : DEFAULT_PRESET)
    @from = libre || (@preset && PRESETS[@preset].call(@to)) || first_worked_on || @to
  end

  # « Tout » : la borne basse est la première heure jamais enregistrée par cette
  # personne dans ce hub. Une date arbitraire (1970) ferait un champ de
  # formulaire absurde et une URL qui ne dit rien.
  def first_worked_on
    Timesheet.where(user: Current.user).minimum(:worked_on)
  end

  def parse_date(value)
    Date.iso8601(value.to_s) if value.present?
  rescue Date::Error
    nil
  end

  def timesheets_csv
    require "csv"
    CSV.generate(headers: true) do |csv|
      # ISC-1240 (#1242) — `hors_forfait` EN PLUS de `facturable`, jamais à sa
      # place : une heure hors forfait est facturable, les deux colonnes valent
      # « oui » ensemble. Un tableur qui somme la colonne `facturable` continue
      # donc de donner le même total qu'avant cette colonne.
      csv << %w[Date Projet Heures Facturable Hors_forfait Kilometres Phase Description]
      @query.entries.sort_by { |e| e[:sheet].worked_on }.reverse.each do |e|
        ts = e[:sheet]
        csv << [ ts.worked_on, e[:project]&.name, ts.hours, (ts.billable ? "oui" : "non"),
                 (ts.beyond_package ? "oui" : "non"),
                 ts.kilometers, ts.phase, ts.description ]
      end
    end
  end
end
