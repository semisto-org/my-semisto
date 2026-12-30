# v2 : l'ÉCHÉANCIER d'Administratif en React (`/app/administration/deadlines`),
# tel que l'écran v1 `Administratio::DeadlinesController#index` le compose :
# les obligations d'UNE structure pour UN exercice, mois par mois, chacune à
# faire, bientôt, en retard, faite ou sans objet, avec d'où vient son état
# (les données ou une coche) et les gestes qu'elle offre ; les compteurs, la
# prochaine échéance, et les obligations écartées pour la structure.
#
# Le calcul reste celui de la v1 (`AdministrativeCalendar`) : mêmes clés,
# mêmes dates, mêmes états. Lecture pure.
class Administratio::EcheancierVue
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :structure, :annee, :calendar

  # `accueil` : la vue de la coquille, qui sait traduire un écran v1 en son
  # adresse v2 quand il est refait (la TVA du trimestre, par exemple).
  def initialize(structure:, annee:, accueil:, today: Date.current)
    @structure, @annee, @accueil = structure, annee, accueil
    @calendar = structure && AdministrativeCalendar.new(structure, annee, today: today)
  end

  def as_json(*)
    return vide unless calendar
    {
      structure: { id: structure.id, nom: structure.name },
      exercice: { annee: annee, libelle: libelle_exercice, du: calendar.range.begin.iso8601, au: calendar.range.end.iso8601 },
      sous_titre: t("subtitle", structure: structure.name, label: libelle_exercice),
      aucune_structure: nil,
      franchise: calendar.vat_liable? ? nil : t("franchise_note", structure: structure.name),
      compteurs: compteurs,
      prochaine: prochaine,
      mois: mois,
      ecartees: ecartees
    }
  end

  private

  def vide
    { structure: nil, exercice: { annee: annee, libelle: annee.to_s, du: nil, au: nil }, sous_titre: "",
      aucune_structure: I18n.t("administratif.echeancier.aucune_structure"), franchise: nil,
      compteurs: { faites: 0, a_faire: 0, en_retard: 0, sans_objet: 0, progression: 100 },
      prochaine: nil, mois: [], ecartees: [] }
  end

  def libelle_exercice = calendar.fiscal_year&.label || annee.to_s

  def compteurs
    c = calendar.counts
    { faites: c[:done], a_faire: c[:open], en_retard: c[:late], sans_objet: c[:not_applicable], progression: calendar.progress }
  end

  def prochaine
    item = calendar.next_open
    item && { id: item.id, titre: item.title, echeance: item.due_on&.iso8601 }
  end

  # Les échéances groupées par mois, dans l'ordre du calendrier ; celles sans
  # date (un conseil inchangé) à la fin, sous « Sans date ».
  def mois
    calendar.items.group_by { |i| i.due_on&.beginning_of_month }.map do |debut, items|
      {
        cle: debut ? debut.strftime("%Y-%m") : "sans-date",
        libelle: debut ? I18n.l(debut, format: "%B %Y").capitalize : t("no_date"),
        echeances: items.map { |i| echeance(i) }
      }
    end
  end

  def echeance(item)
    row = item.record
    {
      id: item.id,
      cle: item.key,
      periode: item.period,
      titre: item.title,
      detail: item.detail.presence,
      aide: item.hint.presence,
      echeance: item.due_on&.iso8601,
      etat: item.state.to_s,
      etat_libelle: t("states.#{item.state}"),
      source: item.source&.to_s,
      provenance: provenance(item),
      fait_le: item.done_on&.iso8601,
      fait_par: item.done_by&.full_name,
      note: (row&.notes.presence unless item.custom?),
      propre: item.custom?,
      ligne_id: row&.id,
      lien: lien(item.link),
      gestes: {
        fait: item.open?,
        sans_objet: item.open?,
        ecarter: item.open? && AdministrativeCalendar::EXCLUDABLE.include?(item.key),
        rouvrir: !item.open? && item.source == :manual,
        supprimer: item.custom? && item.open?,
        modifier: item.custom? && item.open?
      }
    }
  end

  # La ligne grise de la v1 (`_item`) : qui a coché, ou que les données le disent.
  def provenance(item)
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

  def ecartees
    lignes = AdministrativeDeadline.where(structure_id: structure.id, year: AdministrativeDeadline::ALWAYS, status: "not_applicable").index_by(&:key)
    calendar.excluded_keys.map do |cle|
      { cle: cle, libelle: t("excluded.labels.#{cle}"), ligne_id: lignes[cle]&.id }
    end
  end

  # Le lien « Ouvrir » d'une échéance : l'écran v2 quand il existe, sinon
  # l'écran v1, avec la structure et l'exercice. Un lien vers une fiche (un
  # exercice, un subside) ouvre cette fiche dans la liste v2 qui la porte.
  def lien(link)
    return nil unless link
    route, arg = link
    return @accueil.lien(route, **arg) if arg.is_a?(Hash)
    case route
    when :administratio_fiscal_year_path
      @accueil.lien(:administratio_fiscal_years_path, structure_id: arg.structure_id, record: arg.id)
    when :administratio_subsidy_path
      @accueil.lien(:administratio_subsidies_path, structure_id: arg.structure_id, record: arg.id)
    else
      CHEMINS.public_send(route, arg)
    end
  end

  def t(cle, **args) = I18n.t("administratio.deadlines.#{cle}", **args)
end
