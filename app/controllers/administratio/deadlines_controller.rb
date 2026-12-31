# Administratio — L'ÉCHÉANCIER d'une structure pour un exercice (Michael,
# 2026-10-29) : ce qui est à faire, ce qui est fait, ce qui est sans objet.
# Le calcul vit dans `AdministrativeCalendar` ; les gestes posent ou retirent
# un `AdministrativeDeadline` (fait à la main, sans objet, échéance propre).
class Administratio::DeadlinesController < Administratio::BaseController
  before_action :set_structure_and_year, only: :index
  before_action :set_deadline, only: %i[update destroy]

  def index
    # L'échéancier est l'écran React (`/app/administration/deadlines`) : mêmes obligations (le calcul est
    # `AdministrativeCalendar`), mêmes gestes (fait, sans objet, « ne concerne pas la structure » pour tous
    # les exercices, échéance propre) et obligations écartées. La structure (celle du hub, jamais celle d'un
    # autre hub) et l'exercice sont ceux que la garde vient de retenir. Reste servie la page v1 sur
    # `?ancienne=1` : c'est elle que mesurent les sondes de la lentille (barre, cadre, My Bar) et les bancs
    # qui ont besoin d'une page v1 d'Administratif connectée.
    return if params[:ancienne].blank? && redirects_to_react(structure_id: @structure&.id, fiscal_year: @year)

    @calendar = AdministrativeCalendar.new(@structure, @year)
  end

  # Une obligation du catalogue reçoit son état (fait, sans objet, pour un
  # exercice ou pour toujours) ; `key` = « custom » ajoute une échéance propre.
  def create
    structure = current_hub.structures.find(deadline_params[:structure_id])
    attrs = deadline_params.except(:structure_id).to_h
    deadline = if attrs["key"] == AdministrativeDeadline::CUSTOM
                 current_hub.administrative_deadlines.new(structure: structure, status: "todo")
    else
                 current_hub.administrative_deadlines.find_or_initialize_by(
                   structure: structure, key: attrs["key"], year: attrs["year"].to_i, period: attrs["period"].to_s
                 )
    end
    deadline.assign_attributes(attrs)
    deadline.done_by = Current.user if deadline.status == "done"
    if deadline.save
      redirect_to back_to(structure, deadline), notice: t("administratio.deadlines.flash.#{flash_key(deadline)}")
    else
      redirect_to back_to(structure, deadline), alert: deadline.errors.full_messages.to_sentence
    end
  end

  def update
    @deadline.assign_attributes(deadline_params.except(:structure_id, :key, :year, :period))
    @deadline.done_by = Current.user if @deadline.status_changed? && @deadline.status == "done"
    if @deadline.save
      redirect_to back_to(@deadline.structure, @deadline), notice: t("administratio.deadlines.flash.#{flash_key(@deadline)}")
    else
      redirect_to back_to(@deadline.structure, @deadline), alert: @deadline.errors.full_messages.to_sentence
    end
  end

  # Retirer l'état posé : l'obligation redevient ce que les données en disent ;
  # une échéance propre disparaît.
  def destroy
    @deadline.destroy!
    notice = @deadline.custom? ? :deleted : :reopened
    redirect_to back_to(@deadline.structure, @deadline), notice: t("administratio.deadlines.flash.#{notice}")
  end

  private

  def set_structure_and_year
    set_structure_filter(required: true)
    @structure = @filter_structure
    year = params[:year].to_i
    if year.between?(2001, 2199)
      align_fiscal_year_on(year)
    else
      year = fiscal_year_year || Date.current.year
    end
    @fiscal_year_read = true
    @year = year
  end

  def set_deadline = @deadline = current_hub.administrative_deadlines.find(params[:id])

  def deadline_params
    params.require(:deadline).permit(:structure_id, :key, :year, :period, :status, :done_on, :notes, :title, :due_on)
  end

  def flash_key(deadline)
    return :excluded if deadline.always?
    return :added if deadline.custom? && deadline.previously_new_record?
    deadline.status == "todo" ? :reopened : deadline.status
  end

  def back_to(structure, deadline)
    year = deadline.always? ? params.dig(:deadline, :return_year).presence || fiscal_year_year : deadline.year
    administratio_deadlines_path(structure_id: structure.id, year: year)
  end
end
