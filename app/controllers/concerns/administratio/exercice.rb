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
# Un écran qui lit l'exercice appelle `exercice_periode` ; la barre le sait
# (`exercice_lu?`) et dit « Non filtré ici » sur les autres, comme pour la
# structure.
module Administratio::Exercice
  extend ActiveSupport::Concern

  TOUS = "all".freeze
  # What a session opened before 2026-12-31 remembers, and the former links.
  FORMER_TOUS = "tous".freeze
  SESSION = :administratio_exercice

  included do
    before_action :memoriser_exercice
    helper_method :exercice_annee, :exercice_periode, :exercice_annees, :exercice_lu?, :exercice_statuts
  end

  private

  def memoriser_exercice
    valeur = params[:exercice].to_s
    return if valeur.blank?
    choix = tous_les_exercices?(valeur) ? TOUS : annee_exercice_valide(valeur)
    retenir_exercice(choix) if choix
  end

  def tous_les_exercices?(valeur) = [ TOUS, FORMER_TOUS ].include?(valeur)

  # Un écran qui reçoit une date explicite d'un autre exercice (le lien d'une
  # échéance TVA, un listing d'une autre année) y emmène le choix : on ne montre
  # jamais un trimestre 2026 sous une barre qui dit 2025.
  def aligner_exercice_sur(annee)
    return if annee.nil? || exercice_annee.nil? || exercice_annee == annee
    retenir_exercice(annee)
  end

  def retenir_exercice(choix)
    memoire = session[SESSION].is_a?(Hash) ? session[SESSION].dup : {}
    memoire[current_hub.id.to_s] = choix.to_s
    session[SESSION] = memoire
    remove_instance_variable(:@exercice_annee) if defined?(@exercice_annee)
    @exercice_periodes = nil
  end

  # L'année de l'exercice choisi, ou nil pour « tous les exercices ».
  def exercice_annee
    return @exercice_annee if defined?(@exercice_annee)
    memoire = session[SESSION].is_a?(Hash) ? session[SESSION][current_hub.id.to_s] : nil
    @exercice_annee = tous_les_exercices?(memoire) ? nil : (annee_exercice_valide(memoire) || Date.current.year)
  end

  # La plage de dates de l'exercice choisi (nil : aucun filtre). `structure`
  # défaut : celle que l'écran regarde.
  def exercice_periode(structure: structure_de_l_ecran, marquer: true)
    @exercice_lu = true if marquer
    annee = exercice_annee or return nil
    @exercice_periodes ||= {}
    @exercice_periodes[structure&.id] ||= begin
      propre = structure && current_hub.fiscal_years.where(structure_id: structure.id)
                                       .where("EXTRACT(YEAR FROM starts_on) = ?", annee).first
      propre ? propre.range : Date.new(annee).all_year
    end
  end

  def exercice_lu? = @exercice_lu == true

  # Filtre un scope sur l'exercice choisi (colonne date `colonne`).
  def par_exercice(scope, colonne = :date)
    periode = exercice_periode
    periode ? scope.where(colonne => periode) : scope
  end

  # Les années proposées : de la première activité (ou du premier exercice) à
  # l'année en cours, plus récentes d'abord.
  def exercice_annees
    @exercice_annees ||= begin
      premieres = [
        current_hub.fiscal_years.minimum(:starts_on),
        current_hub.expenses.minimum(Arel.sql("COALESCE(invoice_date, created_at::date)")),
        current_hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)")),
        current_hub.transactions.minimum(:date)
      ].compact.map(&:year)
      fin = [ Date.current.year, current_hub.fiscal_years.maximum(:starts_on)&.year, exercice_annee ].compact.max
      debut = [ premieres.min || fin, exercice_annee || fin ].min
      (debut..fin).to_a.reverse
    end
  end

  # { 2025 => "closed", 2026 => "open" } : une année est clôturée quand TOUS ses
  # exercices (de la structure regardée, sinon du hub) le sont.
  def exercice_statuts
    @exercice_statuts ||= begin
      scope = current_hub.fiscal_years
      structure = structure_de_l_ecran
      scope = scope.where(structure_id: structure.id) if structure
      scope.pluck(Arel.sql("EXTRACT(YEAR FROM starts_on)::int"), :status)
           .group_by(&:first)
           .transform_values { |l| l.all? { |_, s| s == "closed" } ? "closed" : "open" }
    end
  end

  def structure_de_l_ecran
    @filter_structure || (@structure if @structure.is_a?(Structure))
  end

  def annee_exercice_valide(valeur)
    a = valeur.to_s.to_i
    a if a.between?(2000, 2100)
  end
end
