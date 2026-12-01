# frozen_string_literal: true

# Gate de disposition legacy (SEQUENCING Phase 10.1, ISC-250).
#
# Invariant : ZÉRO modèle legacy sans disposition. Le manifest ci-dessous fige
# les 158 modèles de l'ancienne app (`~/code/terranova/app/models/**/*.rb`, hors
# `concerns/` et `application_record`). Le gate échoue si un seul de ces modèles
# n'a pas de ligne portant l'un des 4 statuts dans `docs/legacy-disposition.md`.
#
# PORO volontairement sans dépendance Rails/Zeitwerk (namespace top-level dédié,
# requis explicitement par la rake et le test) — pour ne pas rouvrir le module
# autoloadé `Legacy` d'`app/lib/legacy`.
class LegacyDispositionGate
  # 158 modèles legacy (identifiants `namespace/base`, sans .rb). Source de vérité
  # de « ce qui existe côté legacy ». Ré-auditable via `LEGACY_MODELS_ROOT`.
  MODELS = %w[
    academy/holiday academy/idea_note academy/participant_category
    academy/registration_item academy/registration_pack academy/session_feedback
    academy/setting academy/training_attendance academy/training_document
    academy/training_location academy/training_pack_item academy/training_pack
    academy/training_registration academy/training_session academy/training_type
    academy/training
    action activity_event album_media_item album bank_connection
    bank_matching_rule bank_reconciliation bank_transaction bet_team_membership
    bet billing_config bucket_transaction chat_message chowder_item comment
    contact_tag contact credential cycle_period cycle
    design/analysis_section design/annotation design/calendar
    design/client_contribution design/follow_up_visit design/intervention
    design/interview design/media_item design/methodology_item design/methodology
    design/observation_note design/plant_marker design/plant_record
    design/planting_plan design/project_client design/project_document
    design/project_meeting design/project_palette_item design/project_palette
    design/project_template design/project_timesheet design/project
    design/quote_line design/quote design/site_analysis design/soil_sample
    design/team_member
    economic_input economic_output event_action_item event_attendee event_type
    event expense_category expense_note_line expense_note
    expense_project_allocation expense guild_document guild hill_chart_snapshot
    idea_item idea_list knowledge_bookmark knowledge_comment knowledge_section
    knowledge_topic_editor knowledge_topic_revision knowledge_topic lab_membership
    lab location/zone location marketplace_listing member_role member mention note
    notification notion_asset notion_record
    nursery/container nursery/documentation_entry nursery/mother_plant
    nursery/nursery nursery/order_line nursery/order nursery/schedule_slot
    nursery/stock_batch nursery/team_member nursery/timesheet_entry
    nursery/transfer
    organization pitch plant_record
    plant/activity_item plant/ai_summary plant/common_name plant/contributor
    plant/genus plant/illustration_job plant/location plant/note
    plant/nursery_stock plant/palette_item plant/palette plant/photo
    plant/reference plant/species plant/variety
    pole_project post_it post project_membership reaction revenue scope_task scope
    semos_emission semos_rate semos_transaction
    shop/product shop/sale_item shop/sale shop
    strategy/axis strategy/comment_reaction strategy/deliberation_comment
    strategy/deliberation_decider strategy/deliberation strategy/framework
    strategy/key_result strategy/proposal_version strategy/proposal
    strategy/reaction strategy/resource
    subscription task_list task timesheet_service_type timesheet wallet
  ].freeze

  STATUSES = [ "migré ✓", "migré-planifié", "archive-gel", "abandonné" ].freeze
  STATUS_RE = Regexp.union(STATUSES)

  def initialize(doc_path: default_doc_path)
    @doc_path = doc_path
  end

  def doc
    @doc ||= File.read(@doc_path)
  end

  # Lignes du doc portant un statut de disposition.
  def disposition_lines
    @disposition_lines ||= doc.lines.select { |l| l.match?(STATUS_RE) }
  end

  # Un modèle est « disposé » ssi son identifiant apparaît, borné, sur une ligne
  # qui porte aussi un statut. Bornes : ni lettre/chiffre/`_`/`/` avant ou après,
  # pour éviter les faux positifs (`note` dans `plant/note`, `contact` dans
  # `contact_tag`, `event` dans `activity_event`, `shop` dans `shop/product`…).
  def model_disposed?(model)
    re = /(?<![A-Za-z0-9_\/])#{Regexp.escape(model)}(?![A-Za-z0-9_\/])/
    disposition_lines.any? { |l| l.match?(re) }
  end

  def missing
    MODELS.reject { |m| model_disposed?(m) }
  end

  # Optionnel : dérive détectée entre le manifest et l'app legacy réelle si
  # LEGACY_MODELS_ROOT pointe vers `~/code/terranova/app/models`.
  def manifest_drift
    root = ENV["LEGACY_MODELS_ROOT"]
    return nil if root.nil? || root.empty? || !File.directory?(root)

    on_disk = Dir.glob(File.join(root, "**", "*.rb")).filter_map do |path|
      rel = path.sub(%r{\A#{Regexp.escape(root)}/?}, "").sub(/\.rb\z/, "")
      next if rel == "application_record" || rel.start_with?("concerns/")
      rel
    end.sort
    { added: on_disk - MODELS, removed: MODELS - on_disk }
  end

  # Lève si un modèle n'a pas de disposition. Retourne un résumé sinon.
  def verify!
    absent = missing
    unless absent.empty?
      raise "Gate disposition legacy ÉCHOUÉ — #{absent.size} modèle(s) sans " \
            "disposition dans #{@doc_path} :\n  - #{absent.join("\n  - ")}"
    end

    drift = manifest_drift
    if drift && (drift[:added].any? || drift[:removed].any?)
      raise "Gate disposition legacy ÉCHOUÉ — dérive manifest vs app legacy :\n" \
            "  ajoutés côté legacy : #{drift[:added].inspect}\n" \
            "  disparus du manifest : #{drift[:removed].inspect}"
    end

    { models: MODELS.size, disposed: MODELS.size, missing: 0 }
  end

  private

  def default_doc_path
    if defined?(Rails) && Rails.respond_to?(:root) && Rails.root
      Rails.root.join("docs", "legacy-disposition.md").to_s
    else
      File.expand_path("../docs/legacy-disposition.md", __dir__)
    end
  end
end
