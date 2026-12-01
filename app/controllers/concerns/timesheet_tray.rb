# #770 — ce que le PANNEAU de pointage a besoin de savoir : les projets sur
# lesquels la personne peut pointer.
#
# Partagé par les deux contrôleurs qui rendent ce panneau — `my_timesheets#tray`
# à l'ouverture, `timesheets#create` après une saisie. Ils rendent la MÊME vue ;
# ils doivent donc lui donner les mêmes données, calculées une seule fois et au
# même endroit.
#
# #883 — `tray_recent` (les huit dernières lignes) est RETIRÉ avec la liste qu'il
# nourrissait : le panneau ne montre plus que le formulaire. Une requête sans
# lecteur, gardée « au cas où », coûte plus cher qu'une requête absente.
module TimesheetTray
  extend ActiveSupport::Concern

  private

  # Les projets sur lesquels on PEUT pointer : accessibles à cette personne dans
  # ce hub (ISC-444), suivi du temps activé (#112), et ACTIFS. Le `.active` est
  # une correction, pas un raffinement : `Project.accessible_to` ne regarde pas
  # le statut, si bien qu'un projet archivé — voire mis à la corbeille — restait
  # proposé à la saisie. Pointer des heures sur un chantier qu'on a rangé n'a
  # aucun sens, et personne ne serait allé les y chercher.
  #
  # GROUPÉS PAR TYPE, alphabétiques dans chaque groupe (demande Michael,
  # 2026-08-21). Ça remplace l'ordre par usage de #770 : celui-ci mettait le
  # chantier d'où l'on sort en tête, mais rendait la liste IMPRÉVISIBLE — sa
  # place changeait à chaque pointage. Le sélecteur a maintenant une recherche ;
  # retrouver un projet ne dépend plus de sa position.
  #
  # Les groupes eux-mêmes sont alphabétiques par libellé, pour la même raison :
  # un ordre qu'on peut prédire sans connaître le code.
  def trackable_projects
    accessible_projects.active
                       .where(time_tracking_enabled: true)
                       .to_a
                       .sort_by { |p| p.name.to_s.downcase }
  end

  # 2026-10-28 (Michael) — LES TIMESHEETS DU JOUR, listés dans la modale pour
  # qu'on voie ce qui est déjà enregistré avant d'en ajouter un (éviter les
  # doublons). Ceux de la personne, dans ce hub (une ligne d'heures n'a pas de
  # hub : il se lit par le projet de son recording), recordings actifs.
  def todays_timesheets
    Timesheet.joins(:recording).merge(Recording.active.in_hub(current_hub))
             .where(user: Current.user, worked_on: Date.current)
             .includes(recording: :bucket)
             .order(:created_at, :id)
             .to_a
  end

  # Le même ensemble, prêt pour des `<optgroup>` : { libellé du type => projets }.
  # La vue ne refait donc ni le tri ni le groupement — et le sélecteur enrichi
  # lit ses groupes DANS le `<select>`, ce qui garde une seule source de liste.
  def trackable_projects_grouped
    trackable_projects
      .group_by { |p| I18n.t("enums.project_kind.#{p.kind}", default: p.kind.to_s.humanize) }
      .sort_by { |libelle, _| libelle.to_s.downcase }
  end
end
