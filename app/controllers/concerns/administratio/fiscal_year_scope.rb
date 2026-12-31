# 2026-10-22 (Michael) — L'EXERCICE DE TRAVAIL d'Administratif : « pouvoir
# définir sur quel exercice comptable on travaille (directement dans la sidebar)
# et que les données affichées partout ne concernent que cet exercice ».
#
# Le choix se fait dans la barre (`administratio/_barre_exercice`) : un lien
# `?exercice=2025` sur l'écran courant, ou `?exercice=all`. Il est retenu dans la
# session, par hub, si bien qu'il tient d'écran en écran et d'une visite à
# l'autre du même navigateur. Sans choix : l'exercice en cours (l'année civile).
#
# L'exercice est une ANNÉE, parce que la barre sert toutes les structures à la
# fois ; quand l'écran regarde UNE structure dont l'exercice n'est pas civil, la
# période est celle de SON exercice qui commence cette année-là.
#
# Un écran qui lit l'exercice appelle `fiscal_year_period` ; la barre le sait
# (`fiscal_year_read?`) et dit « Non filtré ici » sur les autres, comme pour la
# structure.
module Administratio::FiscalYearScope
  extend ActiveSupport::Concern

  ALL = "all".freeze
  # What a session opened before 2026-12-31 remembers, and the former links.
  FORMER_ALL = "tous".freeze
  SESSION = :administratio_exercice

  included do
    before_action :remember_fiscal_year
    helper_method :fiscal_year_year, :fiscal_year_period, :fiscal_year_years, :fiscal_year_read?, :fiscal_year_statuses
  end

  private

  def remember_fiscal_year
    value = params[:exercice].to_s
    return if value.blank?
    choice = all_fiscal_years?(value) ? ALL : valid_fiscal_year(value)
    retain_fiscal_year(choice) if choice
  end

  def all_fiscal_years?(value) = [ ALL, FORMER_ALL ].include?(value)

  # Un écran qui reçoit une date explicite d'un autre exercice (le lien d'une
  # échéance TVA, un listing d'une autre année) y emmène le choix : on ne montre
  # jamais un trimestre 2026 sous une barre qui dit 2025.
  def align_fiscal_year_on(year)
    return if year.nil? || fiscal_year_year.nil? || fiscal_year_year == year
    retain_fiscal_year(year)
  end

  def retain_fiscal_year(choice)
    memory = session[SESSION].is_a?(Hash) ? session[SESSION].dup : {}
    memory[current_hub.id.to_s] = choice.to_s
    session[SESSION] = memory
    remove_instance_variable(:@fiscal_year_year) if defined?(@fiscal_year_year)
    @fiscal_year_periods = nil
  end

  # L'année de l'exercice choisi, ou nil pour « tous les exercices ».
  def fiscal_year_year
    return @fiscal_year_year if defined?(@fiscal_year_year)
    memory = session[SESSION].is_a?(Hash) ? session[SESSION][current_hub.id.to_s] : nil
    @fiscal_year_year = all_fiscal_years?(memory) ? nil : (valid_fiscal_year(memory) || Date.current.year)
  end

  # La plage de dates de l'exercice choisi (nil : aucun filtre). `structure`
  # défaut : celle que l'écran regarde.
  def fiscal_year_period(structure: screen_structure, marquer: true)
    @fiscal_year_read = true if marquer
    year = fiscal_year_year or return nil
    @fiscal_year_periods ||= {}
    @fiscal_year_periods[structure&.id] ||= begin
      own = structure && current_hub.fiscal_years.where(structure_id: structure.id)
                                       .where("EXTRACT(YEAR FROM starts_on) = ?", year).first
      own ? own.range : Date.new(year).all_year
    end
  end

  def fiscal_year_read? = @fiscal_year_read == true

  # Filtre un scope sur l'exercice choisi (colonne date `colonne`).
  def by_fiscal_year(scope, column = :date)
    period = fiscal_year_period
    period ? scope.where(column => period) : scope
  end

  # Les années proposées : de la première activité (ou du premier exercice) à
  # l'année en cours, plus récentes d'abord.
  def fiscal_year_years
    @fiscal_year_years ||= begin
      first = [
        current_hub.fiscal_years.minimum(:starts_on),
        current_hub.expenses.minimum(Arel.sql("COALESCE(invoice_date, created_at::date)")),
        current_hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)")),
        current_hub.transactions.minimum(:date)
      ].compact.map(&:year)
      finish = [ Date.current.year, current_hub.fiscal_years.maximum(:starts_on)&.year, fiscal_year_year ].compact.max
      start = [ first.min || finish, fiscal_year_year || finish ].min
      (start..finish).to_a.reverse
    end
  end

  # { 2025 => "closed", 2026 => "open" } : une année est clôturée quand TOUS ses
  # exercices (de la structure regardée, sinon du hub) le sont.
  def fiscal_year_statuses
    @fiscal_year_statuses ||= begin
      scope = current_hub.fiscal_years
      structure = screen_structure
      scope = scope.where(structure_id: structure.id) if structure
      scope.pluck(Arel.sql("EXTRACT(YEAR FROM starts_on)::int"), :status)
           .group_by(&:first)
           .transform_values { |l| l.all? { |_, s| s == "closed" } ? "closed" : "open" }
    end
  end

  def screen_structure
    @filter_structure || (@structure if @structure.is_a?(Structure))
  end

  def valid_fiscal_year(value)
    a = value.to_s.to_i
    a if a.between?(2000, 2100)
  end
end
