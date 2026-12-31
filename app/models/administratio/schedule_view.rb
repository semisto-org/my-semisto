# v2 : l'ÉCHÉANCIER d'Administratif en React (`/app/administration/deadlines`),
# tel que l'écran v1 `Administratio::DeadlinesController#index` le compose :
# les obligations d'UNE structure pour UN exercice, mois par mois, chacune à
# faire, bientôt, en retard, faite ou sans objet, avec d'où vient son état
# (les données ou une coche) et les gestes qu'elle offre ; les compteurs, la
# prochaine échéance, et les obligations écartées pour la structure.
#
# Le calcul reste celui de la v1 (`AdministrativeCalendar`) : mêmes clés,
# mêmes dates, mêmes états. Lecture pure.
class Administratio::ScheduleView
  PATHS = Rails.application.routes.url_helpers

  attr_reader :structure, :year, :calendar

  # `accueil` : la vue de la coquille, qui sait traduire un écran v1 en son
  # adresse v2 quand il est refait (la TVA du trimestre, par exemple).
  def initialize(structure:, year:, accueil:, today: Date.current)
    @structure, @year, @home = structure, year, accueil
    @calendar = structure && AdministrativeCalendar.new(structure, year, today: today)
  end

  def as_json(*)
    return empty unless calendar
    {
      structure: { id: structure.id, name: structure.name },
      fiscal_year: { year: year, label: fiscal_year_label, from: calendar.range.begin.iso8601, until: calendar.range.end.iso8601 },
      subtitle: t("subtitle", structure: structure.name, label: fiscal_year_label),
      no_structure: nil,
      franchise: calendar.vat_liable? ? nil : t("franchise_note", structure: structure.name),
      counts: counts,
      next_one: next_one,
      month: month,
      dismissed: dismissed
    }
  end

  private

  def empty
    { structure: nil, fiscal_year: { year: year, label: year.to_s, from: nil, until: nil }, subtitle: "",
      no_structure: I18n.t("administratif.echeancier.aucune_structure"), franchise: nil,
      counts: { done: 0, to_do: 0, overdue: 0, without_object: 0, progress: 100 },
      next_one: nil, month: [], dismissed: [] }
  end

  def fiscal_year_label = calendar.fiscal_year&.label || year.to_s

  def counts
    c = calendar.counts
    { done: c[:done], to_do: c[:open], overdue: c[:late], without_object: c[:not_applicable], progress: calendar.progress }
  end

  def next_one
    item = calendar.next_open
    item && { id: item.id, title: item.title, due_date: item.due_on&.iso8601 }
  end

  # Les échéances groupées par mois, dans l'ordre du calendrier ; celles sans
  # date (un conseil inchangé) à la fin, sous « Sans date ».
  def month
    calendar.items.group_by { |i| i.due_on&.beginning_of_month }.map do |start, items|
      {
        key: start ? start.strftime("%Y-%m") : "sans-date",
        label: start ? I18n.l(start, format: "%B %Y").capitalize : t("no_date"),
        due_dates: items.map { |i| due_date(i) }
      }
    end
  end

  def due_date(item)
    row = item.record
    {
      id: item.id,
      key: item.key,
      period: item.period,
      title: item.title,
      detail: item.detail.presence,
      help: item.hint.presence,
      due_date: item.due_on&.iso8601,
      state: item.state.to_s,
      state_label: t("states.#{item.state}"),
      source: item.source&.to_s,
      origin: origin(item),
      done_on: item.done_on&.iso8601,
      done_by: item.done_by&.full_name,
      note: (row&.notes.presence unless item.custom?),
      own: item.custom?,
      row_id: row&.id,
      link: link(item.link),
      gestures: {
        done: item.open?,
        without_object: item.open?,
        dismiss: item.open? && AdministrativeCalendar::EXCLUDABLE.include?(item.key),
        reopen: !item.open? && item.source == :manual,
        delete_item: item.custom? && item.open?,
        edit: item.custom? && item.open?
      }
    }
  end

  # La ligne grise de la v1 (`_item`) : qui a coché, ou que les données le disent.
  def origin(item)
    if item.done? && item.source == :manual
      date = I18n.l(item.done_on)
      item.done_by ? t("source.done_manual", date: date, name: item.done_by.full_name) : t("source.done_manual_anonymous", date: date)
    elsif item.done? && item.done_on
      "#{t("source.done_data", date: I18n.l(item.done_on))} · #{t("source.data")}"
    elsif item.done?
      t("source.data")
    elsif item.not_applicable? && item.source == :manual
      t("source.not_applicable_manual")
    elsif item.not_applicable?
      t("source.data")
    end
  end

  def dismissed
    rows = AdministrativeDeadline.where(structure_id: structure.id, year: AdministrativeDeadline::ALWAYS, status: "not_applicable").index_by(&:key)
    calendar.excluded_keys.map do |key|
      { key: key, label: t("excluded.labels.#{key}"), row_id: rows[key]&.id }
    end
  end

  # Le lien « Ouvrir » d'une échéance : l'écran v2 quand il existe, sinon
  # l'écran v1, avec la structure et l'exercice. Un lien vers une fiche (un
  # exercice, un subside) ouvre cette fiche dans la liste v2 qui la porte.
  def link(link)
    return nil unless link
    route, arg = link
    return @home.link(route, **arg) if arg.is_a?(Hash)
    case route
    when :administratio_fiscal_year_path
      @home.link(:administratio_fiscal_years_path, structure_id: arg.structure_id, record: arg.id)
    when :administratio_subsidy_path
      @home.link(:administratio_subsidies_path, structure_id: arg.structure_id, record: arg.id)
    else
      PATHS.public_send(route, arg)
    end
  end

  def t(key, **args) = I18n.t("administratio.deadlines.#{key}", **args)
end
