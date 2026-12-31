# Nurserio (P.3) — présentation de l'app interne pépinière : badges de statut
# (vocabulaire FR legacy), bouton primaire unique par état, accent de pôle.
module NurserioHelper
  ACCENT = "#EF9B0D".freeze # pôle Pépinière (nav My Semisto « Pépinière »)

  ORDER_STATUS_BADGE = {
    "new"        => "bg-humus-50 text-humus-700 ring-humus-200",
    "processing" => "bg-brand-50 text-brand-700 ring-brand-200",
    "ready"      => "bg-success-50 text-success-700 ring-success-100",
    "picked_up"  => "bg-loam-100 text-loam-500 ring-loam-200",
    "cancelled"  => "bg-danger-50 text-danger-600 ring-danger-100"
  }.freeze

  BATCH_STATUS_BADGE = {
    "available"     => "bg-success-50 text-success-700 ring-success-100",
    "in_production" => "bg-brand-50 text-brand-700 ring-brand-200",
    "sold_out"      => "bg-humus-50 text-humus-700 ring-humus-200",
    "archived"      => "bg-loam-100 text-loam-500 ring-loam-200"
  }.freeze

  # Badge de statut de commande : [classes, libellé FR]. Réutilisé partout.
  def order_status_badge(status)
    [ ORDER_STATUS_BADGE.fetch(status, "bg-loam-100 text-loam-500 ring-loam-200"),
      t("nurserio.statuses.#{status}") ]
  end

  def batch_status_badge(status)
    [ BATCH_STATUS_BADGE.fetch(status, "bg-loam-100 text-loam-500 ring-loam-200"),
      t("nurserio.lot_statuses.#{status}") ]
  end

  # LE bouton primaire unique selon l'état ({ label:, path: }), ou nil (état final).
  def nurserio_primary_action(order)
    case order.status
    when "new"        then { label: t("nurserio.orders.action_process"), path: process_order_nurserio_order_path(order) }
    when "processing" then { label: t("nurserio.orders.action_ready"),   path: ready_nurserio_order_path(order) }
    when "ready"      then { label: t("nurserio.orders.action_pickup"),  path: pick_up_nurserio_order_path(order) }
    end
  end

  # Le stepper 4 étapes EN AFFICHAGE (index de l'étape atteinte). cancelled = -1.
  NURSERIO_STEPS = %w[new processing ready picked_up].freeze
  def nurserio_step_index(status)
    NURSERIO_STEPS.index(status) || -1
  end
end
