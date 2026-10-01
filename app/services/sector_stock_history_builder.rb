require "set"

class SectorStockHistoryBuilder
  SectorSummary = Struct.new(
    :sector,
    :latest_stock_count,
    :history_stock_count,
    :latest_total_trade_value,
    :latest_weighted_change_rate,
    keyword_init: true
  ) do
    def unassigned?
      sector.unassigned?
    end
  end

  def latest_snapshot
    @latest_snapshot ||=
      MarketSnapshot.where(status: "success", id: SnapshotItem.select(:market_snapshot_id))
                    .to_a
                    .max_by { |snapshot| [ snapshot.trade_date, snapshot_type_rank(snapshot) ] }
  end

  def sector_summaries
    return [] if latest_snapshot.blank?

    current_groups = DashboardBuilder.new(latest_snapshot).groups
    current_sector_ids = current_groups.map { |group| group.sector.id }
    historical_sector_ids = stock_ids_by_sector_id.keys
    sectors_by_id = Sector.where(id: current_sector_ids + historical_sector_ids).index_by(&:id)

    current_summaries = current_groups.map do |group|
      build_summary(
        sector: group.sector,
        latest_stock_count: group.items.size,
        latest_total_trade_value: group.total_trade_value,
        latest_weighted_change_rate: group.weighted_change_rate
      )
    end

    historical_summaries = (historical_sector_ids - current_sector_ids).filter_map do |sector_id|
      sector = sectors_by_id[sector_id]
      next if sector.blank?

      build_summary(
        sector: sector,
        latest_stock_count: 0,
        latest_total_trade_value: 0,
        latest_weighted_change_rate: BigDecimal("0")
      )
    end

    current_summaries + historical_summaries.sort_by do |summary|
      [ summary.unassigned? ? 1 : 0, summary.sector.name ]
    end
  end

  def items_for(sector)
    stock_ids = stock_ids_by_sector_id.fetch(sector.id, Set.new)

    stock_ids.filter_map { |stock_id| latest_items_by_stock_id[stock_id] }
             .sort_by { |item| item_sort_key(item) }
  end

  private

  def build_summary(sector:, latest_stock_count:, latest_total_trade_value:,
                    latest_weighted_change_rate:)
    SectorSummary.new(
      sector: sector,
      latest_stock_count: latest_stock_count,
      history_stock_count: stock_ids_by_sector_id.fetch(sector.id, Set.new).size,
      latest_total_trade_value: latest_total_trade_value,
      latest_weighted_change_rate: latest_weighted_change_rate
    )
  end

  def stock_ids_by_sector_id
    @stock_ids_by_sector_id ||= begin
      sector_stock_ids = Hash.new { |hash, key| hash[key] = Set.new }

      history_items.each do |item|
        sector = sector_for(item.stock, item.market_snapshot.trade_date)
        sector_stock_ids[sector.id] << item.stock_id
      end

      sector_stock_ids
    end
  end

  def latest_items_by_stock_id
    @latest_items_by_stock_id ||= begin
      items_by_stock = {}

      history_items.sort_by { |item| item_sort_key(item) }.each do |item|
        items_by_stock[item.stock_id] ||= item
      end

      items_by_stock
    end
  end

  def history_items
    @history_items ||= SnapshotItem.joins(:market_snapshot)
                                   .merge(MarketSnapshot.where(status: "success"))
                                   .includes(:market_snapshot, stock: { sector_assignments: :sector })
                                   .to_a
  end

  def sector_for(stock, date)
    assignment = stock.sector_assignments
                      .select { |record| record.effective_on <= date }
                      .max_by { |record| [ record.effective_on, record.id ] }

    assignment&.sector || unassigned_sector
  end

  def unassigned_sector
    @unassigned_sector ||= Sector.unassigned
  end

  def item_sort_key(item)
    [
      -item.market_snapshot.trade_date.jd,
      -snapshot_type_rank(item.market_snapshot),
      -item.trade_value,
      item.stock.name
    ]
  end

  def snapshot_type_rank(snapshot)
    snapshot.snapshot_type == "closing" ? 1 : 0
  end
end
