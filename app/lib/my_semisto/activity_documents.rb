module MySemisto
  # ISC-266 — documents de formation d'une activité, pour le portail.
  #
  # #1015 — LA REQUÊTE N'EST PLUS ICI : elle est partagée avec la sous-page
  # « Documents » de l'outil Formation, donc elle vit dans `TrainingDocuments`,
  # côté spine. Ce module garde son nom et sa signature — les appels du portail
  # sont inchangés — et délègue, pour qu'il n'y ait jamais deux lectures des
  # mêmes documents.
  module ActivityDocuments
    module_function

    def for(project) = ::TrainingDocuments.for(project)

    def counts_for(project_ids) = ::TrainingDocuments.counts_for(project_ids)
  end
end
