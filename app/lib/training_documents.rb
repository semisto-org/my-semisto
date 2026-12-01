# LA LECTURE DES DOCUMENTS DE FORMATION — une seule, pour les deux portes.
#
# Un document est un `TrainingDocument` composé dans le bucket du projet
# `kind: academy` (spine « Tout est un Recording ») ; jamais un modèle parallèle.
# Tri de lecture `uploaded_at desc` (parité legacy). Le fichier et le blob sont
# préchargés.
#
# #1015 — la requête vivait sous `MySemisto::ActivityDocuments`, c'est-à-dire
# dans le portail, parce que le portail était le seul écran à lire ces
# documents. La sous-page « Documents » de l'outil Formation les lit maintenant
# aussi : la requête n'appartient plus au portail, elle appartient à la spine.
# `MySemisto::ActivityDocuments` reste en place et délègue ici — les appels du
# portail sont inchangés, et il n'y a toujours qu'une requête à tenir.
module TrainingDocuments
  module_function

  # Les documents actifs (non corbeille) d'une activité, du plus récent au plus
  # ancien. Renvoie les recordables `TrainingDocument` (avec leur recording et
  # leur pièce jointe préchargés).
  def for(project)
    Recording.active
             .where(recordable_type: "TrainingDocument", bucket_id: project.id)
             .joins("JOIN training_documents td ON td.id = recordings.recordable_id")
             .order(Arel.sql("td.uploaded_at DESC, recordings.id DESC"))
             .preload(recordable: { file_attachment: :blob })
             .map(&:recordable)
  end

  # Nombre de documents actifs par activité (une seule requête groupée) — pour la
  # liste Academy (« {n} doc(s) ») et la porte « Documents » de l'outil.
  def counts_for(project_ids)
    return {} if project_ids.blank?

    Recording.active
             .where(recordable_type: "TrainingDocument", bucket_id: project_ids)
             .group(:bucket_id)
             .count
  end
end
