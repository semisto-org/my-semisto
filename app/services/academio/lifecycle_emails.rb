module Academio
  # 2026-10-28 (Michael) — LES EMAILS AUTOMATIQUES DÉJÀ EN PLACE, vus depuis le
  # workflow. Ils gardent leur moteur (`AcademyLifecycleEmailsJob`) et ses
  # règles fines (jour exact, échéancier, duo, solde) ; le workflow les montre
  # comme des étapes de leur phase, et chacun s'allume ou s'éteint là, d'un clic
  # (le même réglage `email_settings` du type).
  #
  # Un seul doublon existe entre les deux mondes : le rappel J-7 avant chaque
  # séance et un email « infos pratiques » du workflow, la même semaine. Quand la
  # session a LANCÉ un workflow qui écrit aux participant·es avant la formation,
  # c'est lui qui parle : le rappel se tait.
  class LifecycleEmails
    BUILT_IN = [
      { kind: "confirmation", phase: "publish" },
      { kind: "deposit_reminder", phase: "publish" },
      { kind: "installments", phase: "before" },
      { kind: "reminder", phase: "before" },
      { kind: "balance", phase: "before" },
      { kind: "feedback", phase: "after" }
    ].freeze

    def self.for_phase(phase) = BUILT_IN.select { |e| e[:phase] == phase }.map { |e| e[:kind] }

    # Le workflow du type écrit-il aux participant·es avant la formation ?
    def self.type_replaces_reminder?(type)
      return false if type.nil?

      WorkflowAction.joins(:step)
                    .where(workflow_steps: { training_type_id: type.id, phase: "before" }, kind: "email")
                    .where("'participants' = ANY (workflow_actions.recipients)")
                    .exists?
    end

    # Pour CETTE session : le rappel J-7 se tait-il au profit du workflow ?
    def self.reminder_replaced?(activity)
      activity.workflow_started_at.present? && type_replaces_reminder?(activity.training_type)
    end
  end
end
