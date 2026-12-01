module Experience
  # Semisto Experience, convention v2 (2026-10-12) — L'ALERTE « MINIMUM PAS
  # ATTEINT ». Chaque matin, une session retenue qui a lieu dans les sept jours
  # et n'a pas son minimum d'inscrits vaut UN email à la coordination Academy :
  # elle en parle avec le ou la formateur·rice, puis décide d'annuler
  # (Experience::Cancellation) ou de maintenir. Rien n'est annulé d'office.
  class MinAlert
    def self.run!(today = Date.current)
      ExperienceProposal.due_for_min_alert(today).includes(:project, :experience_slot, experience_trainer: :contact)
                        .select(&:below_min?).each do |proposal|
        ExperienceMailer.below_min(proposal).deliver_later
        proposal.update_columns(below_min_alerted_at: Time.current)
      end
    end
  end
end
