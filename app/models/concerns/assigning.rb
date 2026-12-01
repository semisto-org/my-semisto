# Qui a confié ce travail.
#
# La règle vit sur le MODÈLE, pas sur les écrans qui assignent. Il y en a six —
# le formulaire d'une tâche, celui d'une sous-tâche, celui d'une carte, l'API
# `PATCH /assignees`, Nova et les importeurs — et l'assignation passe partout par
# `assignee_ids=`, qui construit la jointure sans passer par un contrôleur. Poser
# la règle ailleurs qu'ici, c'est la voir oubliée au premier chemin ajouté.
module Assigning
  extend ActiveSupport::Concern

  included do
    belongs_to :assigner, class_name: "User", optional: true

    before_create { self.assigner ||= Current.user }

    # Ce que j'ai confié à quelqu'un d'autre. « Others » est dans leur phrase :
    # s'assigner une tâche à soi-même, c'est la prendre, pas la confier.
    scope :confiees_par, ->(user) { where(assigner: user).where.not(user_id: user.id) }

    # ISC-44 (it. 7 loop) — être assigné prévient TOUT DE SUITE : canal dirigé,
    # comme la mention et le ping. Ici et pas aux écrans, pour la même raison
    # que l'assigner : tous les chemins traversent la jointure. Gardes : sans
    # assigneur (import, job — Current.user absent) = silence ; s'assigner
    # soi-même = silence ; une IA n'est pas notifiée ; le pipeline calme vit
    # dans notify!. `notified_assignment?` laisse chaque jointure taire ses cas
    # mécaniques (l'occurrence de série, déjà annoncée par sa série).
    after_create_commit :notify_assignee

    # ISC-616 — assigner Nova, c'est lui confier le travail : elle lit la tâche
    # et répond en commentaire. Ici pour la même raison que notify_assignee :
    # tous les chemins d'assignation traversent la jointure. Mêmes silences que
    # la notification (mécanique sans assigneur = import/occurrence de série ;
    # une IA n'en convoque pas une autre).
    after_create_commit :summon_nova_assignee
  end

  private

  def notify_assignee
    return if user.nil? || user.ai?
    return if assigner.nil? || assigner_id == user_id
    return unless notified_assignment?

    rec = assignment_recording
    return unless rec

    rec.notify!(kind: "assignment", actor: assigner, recipients: [ user ])
  end

  def summon_nova_assignee
    return unless user&.ai?
    return if assigner.nil? || assigner.ai?
    return unless notified_assignment?

    rec = assignment_recording
    return unless rec

    NovaAssignmentJob.perform_later(rec.id, assigner_id)
  end

  def notified_assignment? = true
end
