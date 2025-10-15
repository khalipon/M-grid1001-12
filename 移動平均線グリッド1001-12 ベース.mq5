//+------------------------------------------------------------------+
//|                    XAU Grid + 統合評価システム v1.1             |
//|                コンパイルエラー解決 + グリッド特化               |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| ★評価モジュール使用切り替え（ここだけ変更すればOK）★            |
//+------------------------------------------------------------------+
// 最適化時はこの行を有効化
#define USE_EVALUATION_MODULES
//+------------------------------------------------------------------+
//| 評価モード選択（1つだけtrueにする）                              |
//+------------------------------------------------------------------+
#ifdef USE_EVALUATION_MODULES
   input group "========== 評価モード選択（1つだけON） =========="
   input bool UseCoherenceCheck = false;      // 整合性チェック使用（過最適化検出）
   input bool UseRobustnessTest = false;      // ロバストテスト使用（統計的安定性評価）
   input bool UseHybridMode = false;          // ハイブリッド使用（整合性+ロバスト両方）
   // 全てfalse = シンプルDD極小化モード（最速・開発用）
#endif
//+------------------------------------------------------------------+
//| 皮むきモード設定                                      |
//+------------------------------------------------------------------+
input group "========== 皮むき最適化モード =========="
input bool IsPhaseTwo = false;                    // 皮むきモード使用
input double InpDDGapIdealMin = 3.0;              // DD乖離理想範囲：最小値（%）
input double InpDDGapIdealMax = 8.0;              // DD乖離理想範囲：最大値（%）
input double InpDDGapAcceptMin = 2.0;             // DD乖離許容範囲：最小値（%）
input double InpDDGapAcceptMax = 12.0;            // DD乖離許容範囲：最大値（%）
input double InpDDGapIdealBonus = 1.3;            // DD乖離理想範囲時のボーナス倍率
input double InpDDGapBadPenalty = 0.5;            // DD乖離範囲外時のペナルティ倍率


//+------------------------------------------------------------------+
//| インクルードファイル（条件付き読み込み）                         |
//+------------------------------------------------------------------+
#ifdef USE_EVALUATION_MODULES
   #include "CoherenceCheck_Fixed.mqh"
   #include "RobustnessTest13_GridOptimized.mqh"
#endif
//+------------------------------------------------------------------+
//| グリッド範囲計算設定                                             |
//+------------------------------------------------------------------+
input group "========== グリッド範囲計算設定 =========="
enum RANGE_CALCULATION_METHOD {
    METHOD_CANDLESTICK,    // ローソク足高値安値方式
    METHOD_MA_ATR_BAND     // MA中心ATRバンド方式（推奨）
};
input RANGE_CALCULATION_METHOD range_method = METHOD_CANDLESTICK;  // グリッド範囲の計算方法

input group "--- ローソク足方式用設定 ---"
input ENUM_TIMEFRAMES input_timeframe = PERIOD_H4;                // グリッド更新時間足（ローソク足方式用）
input int input_bars_count = 10;                                   // 高値安値計算用の過去バー数

input group "--- MA-ATRバンド方式用設定（推奨） ---"
input ENUM_TIMEFRAMES ma_center_timeframe = PERIOD_H1;             // MA中心計算用時間足（MA-ATR方式用）
input int ma_center_period = 50;                                   // MA中心の期間（MA-ATR方式用）
input ENUM_MA_METHOD ma_center_method = MODE_SMA;                  // MA中心の計算方法
input ENUM_APPLIED_PRICE ma_center_price = PRICE_CLOSE;            // MA中心の適用価格
input double atr_range_multiplier = 15.0;                          // ATRレンジ幅倍率（大きいほど広範囲）★最適化推奨★

input group "========== ポジション管理 =========="
input int input_honsuu = 35;                                       // グリッド分割数（多いほど細かい）★最適化推奨★
input int max_total_positions = 8;                                // 同時保有ポジション数の上限

//+------------------------------------------------------------------+
//| MA乖離フィルター設定                                             |
//+------------------------------------------------------------------+
input group "========== MA乖離フィルター設定 =========="
input bool use_order_stop_filter = false;                          // MA乖離フィルター使用（新規発注停止
input ENUM_TIMEFRAMES filter_ma_timeframe = PERIOD_D1;             // フィルター用MA時間足
input int filter_ma_period = 55;                                   // フィルター用MA期間
input double order_stop_threshold = 1.8;                           // MA乖離閾値（%）：超えたら発注停止

//+------------------------------------------------------------------+
//| ネットポジション管理設定（マーケットニュートラル戦略）               |
//+------------------------------------------------------------------+
input group "========== ネットポジション管理設定 =========="
input bool enable_forced_balance = true;                           // 偏り超過時に反対方向注文を強制配置

//+------------------------------------------------------------------+
//| パフォーマンス最適化設定                                         |
//+------------------------------------------------------------------+
input group "========== パフォーマンス最適化（通常変更不要） =========="
input int lightweight_tick_interval = 5;                           // 軽量Tick処理間隔（秒）
input int max_positions_check = 10;                                // ポジションチェック最大数（軽量化）
input int max_orders_check = 10;                                   // 注文チェック最大数（軽量化）
input int buffer_cleanup_hours = 2;                                // バッファクリーンアップ間隔（時間）

//+------------------------------------------------------------------+
//| 基本取引設定                                                     |
//+------------------------------------------------------------------+
input group "========== 基本取引設定 =========="
input int MagicNumber = 123;                                       // マジックナンバー（EA識別用）
input double lots = 0.01;                                          // ロットサイズ
input int slippage = 10;                                           // スリッページ許容範囲（ポイント）
input bool use_stoploss = true;                                    // ストップロス使用

input group "========== 価格閾値設定（通常変更不要） =========="
input double priceThreshold_percent = 0.0025;                      // 同一価格付近への注文制限（価格の%）
input double min_grid_spacing_percent = 0.0038;                    // グリッド最小間隔（価格の%）

//+------------------------------------------------------------------+
//| ATRベースSL/TP設定                                              |
//+------------------------------------------------------------------+
input group "========== ATRベースSL/TP設定 =========="
input double sl_atr_multiplier = 5;                                // SL距離＝ATR×この倍率 ★最適化推奨★
enum SLTP_RATIO_OPTIONS {
    RATIO_5_TO_1 = 0,    // SL:TP = 5:1（超安全型）
    RATIO_4_5_TO_1 = 1,  // SL:TP = 4.5:1
    RATIO_4_TO_1 = 2,    // SL:TP = 4:1（安全型）
    RATIO_3_5_TO_1 = 3,  // SL:TP = 3.5:1
    RATIO_3_TO_1 = 4,    // SL:TP = 3:1（バランス型）
    RATIO_2_5_TO_1 = 5,  // SL:TP = 2.5:1
    RATIO_2_TO_1 = 6     // SL:TP = 2:1（効率型）
};
input SLTP_RATIO_OPTIONS sl_tp_ratio_option = RATIO_2_TO_1;       // SL:TP比率選択 ★最適化推奨★
input ENUM_TIMEFRAMES atr_timeframe = PERIOD_D1;                  // ATR計算用時間足
input int atr_period = 14;                                          // ATR計算期間
input ENUM_ORDER_TYPE_FILLING input_filling_mode = ORDER_FILLING_FOK;  // 注文約定方法

//+------------------------------------------------------------------+
//| グローバル変数                                                   |
//+------------------------------------------------------------------+
double price_array[];
int effective_grid_count;
double upper_price, lower_price;

datetime last_grid_update = 0;
datetime last_m1_bar_time = 0;
datetime last_lightweight_tick = 0;
datetime last_buffer_cleanup = 0;

int atr_handle = INVALID_HANDLE;
int ma_center_handle = INVALID_HANDLE;
int filter_ma_handle = INVALID_HANDLE;

bool order_stop_active = false;

int g_max_net_position_imbalance = 0;

//+------------------------------------------------------------------+
//| 価格ベース閾値計算                                               |
//+------------------------------------------------------------------+
double GetPriceThreshold(double reference_price)
{
   return reference_price * (priceThreshold_percent / 100.0);
}

double GetMinGridSpacing(double reference_price)
{
   return reference_price * (min_grid_spacing_percent / 100.0);
}

//+------------------------------------------------------------------+
//| ユーティリティ関数                                               |
//+------------------------------------------------------------------+
double GetSLTPRatio()
{
   switch(sl_tp_ratio_option) {
      case RATIO_5_TO_1: return 5.0;
      case RATIO_4_5_TO_1: return 4.5;
      case RATIO_4_TO_1: return 4.0;
      case RATIO_3_5_TO_1: return 3.5;
      case RATIO_3_TO_1: return 3.0;
      case RATIO_2_5_TO_1: return 2.5;
      case RATIO_2_TO_1: return 2.0;
      default: return 2.5;
   }
}

double getATRValue(int shift)
{
   if(atr_handle == INVALID_HANDLE) return 0.001;
   double buffer[1];
   if(CopyBuffer(atr_handle, 0, shift, 1, buffer) != 1) return 0.001;
   return buffer[0];
}

//+------------------------------------------------------------------+
//| ネットポジション計算                                             |
//+------------------------------------------------------------------+
int CalculateNetPosition()
{
   int long_count = 0;
   int short_count = 0;
   
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      
      ENUM_POSITION_TYPE pos_type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(pos_type == POSITION_TYPE_BUY)
         long_count++;
      else if(pos_type == POSITION_TYPE_SELL)
         short_count++;
   }
   
   return long_count - short_count;
}

//+------------------------------------------------------------------+
//| 待機注文のネットポジション計算                                   |
//+------------------------------------------------------------------+
int CalculatePendingNetPosition()
{
   int buy_orders = 0;
   int sell_orders = 0;
   
   for(int i = 0; i < OrdersTotal(); i++)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket <= 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != MagicNumber) continue;
      
      ENUM_ORDER_TYPE order_type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(order_type == ORDER_TYPE_BUY_LIMIT || order_type == ORDER_TYPE_BUY_STOP)
         buy_orders++;
      else if(order_type == ORDER_TYPE_SELL_LIMIT || order_type == ORDER_TYPE_SELL_STOP)
         sell_orders++;
   }
   
   return buy_orders - sell_orders;
}

//+------------------------------------------------------------------+
//| MA乖離フィルター機能                                             |
//+------------------------------------------------------------------+
double GetPriceDeviationFromFilterMA()
{
   if(filter_ma_handle == INVALID_HANDLE)
      return 0.0;
   
   double ma_value[1];
   if(CopyBuffer(filter_ma_handle, 0, 0, 1, ma_value) != 1)
      return 0.0;
   
   double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double deviation = MathAbs((current_price - ma_value[0]) / ma_value[0]) * 100.0;
   
   return deviation;
}

void UpdateDeviationFilters()
{
   if(!use_order_stop_filter)
      return;
   
   double deviation = GetPriceDeviationFromFilterMA();
   
   bool should_activate = (deviation >= order_stop_threshold);
   
   if(should_activate && !order_stop_active)
   {
      order_stop_active = true;
      Print("★MA乖離フィルター発動（新規発注停止）乖離率: ", 
            NormalizeDouble(deviation, 2), "%");
      order_all_delete();
   }
   else if(!should_activate && order_stop_active)
   {
      order_stop_active = false;
      Print("★MA乖離フィルター解除（新規発注停止）");
   }
}

//+------------------------------------------------------------------+
//| グリッド範囲計算                                                 |
//+------------------------------------------------------------------+
bool GetHighLowPrices()
{
   if(range_method == METHOD_CANDLESTICK)
      return GetHighLowPricesCandlestick();
   else
      return GetHighLowPricesMA_ATR();
}

bool GetHighLowPricesCandlestick()
{
   double high_array[], low_array[];
   long available_bars = SeriesInfoInteger(_Symbol, input_timeframe, SERIES_BARS_COUNT);
   int bars_to_copy = MathMin(input_bars_count, (int)available_bars);
   
   if(bars_to_copy < 2) return false;
   
   ArrayResize(high_array, bars_to_copy);
   ArrayResize(low_array, bars_to_copy);
   
   if(CopyHigh(_Symbol, input_timeframe, 0, bars_to_copy, high_array) != bars_to_copy) 
      return false;
   if(CopyLow(_Symbol, input_timeframe, 0, bars_to_copy, low_array) != bars_to_copy) 
      return false;
   
   upper_price = high_array[ArrayMaximum(high_array)];
   lower_price = low_array[ArrayMinimum(low_array)];
   
   ArrayFree(high_array);
   ArrayFree(low_array);
   return true;
}

bool GetHighLowPricesMA_ATR()
{
   if(ma_center_handle == INVALID_HANDLE) return false;
   
   double ma_center[1];
   if(CopyBuffer(ma_center_handle, 0, 0, 1, ma_center) != 1) return false;
   
   double current_atr = getATRValue(0);
   if(current_atr <= 0) return false;
   
   double half_range = current_atr * atr_range_multiplier;
   upper_price = ma_center[0] + half_range;
   lower_price = ma_center[0] - half_range;
   
   return true;
}

void CalculateGridPrices()
{
   double price_range = upper_price - lower_price;
   
   double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double min_step = GetMinGridSpacing(current_price) * 1.5;
   
   int max_possible_grids = (int)(price_range / min_step) + 1;
   
   effective_grid_count = MathMin(input_honsuu, max_possible_grids);
   if(effective_grid_count < 3) effective_grid_count = 3;
   
   ArrayResize(price_array, effective_grid_count);
   double step_size = price_range / (effective_grid_count - 1);
   
   for(int i = 0; i < effective_grid_count; i++)
      price_array[i] = NormalizeDouble(upper_price - i * step_size, _Digits);
}

//+------------------------------------------------------------------+
//| ネットポジションバランス管理                                     |
//+------------------------------------------------------------------+
bool ShouldPlaceLongOrder(int current_net_position, int pending_net_position)
{
   int total_net = current_net_position + pending_net_position;
   
   // ネット偏りが限界を超えている場合、バランスを取る方向のみ許可
   if(total_net >= g_max_net_position_imbalance)
      return false;  // ロング過多、ショートのみ許可
   
   if(total_net <= -g_max_net_position_imbalance)
      return true;   // ショート過多、ロング優先
   
   // 中立範囲内なら両方向OK
   return true;
}

bool ShouldPlaceShortOrder(int current_net_position, int pending_net_position)
{
   int total_net = current_net_position + pending_net_position;
   
   // ネット偏りが限界を超えている場合、バランスを取る方向のみ許可
   if(total_net <= -g_max_net_position_imbalance)
      return false;  // ショート過多、ロングのみ許可
   
   if(total_net >= g_max_net_position_imbalance)
      return true;   // ロング過多、ショート優先
   
   // 中立範囲内なら両方向OK
   return true;
}

void PlaceBalancingOrders(int current_net_position, int pending_net_position)
{
   if(!enable_forced_balance) return;
   
   int total_net = current_net_position + pending_net_position;
   
   // 偏りが限界を超えた場合、反対方向の注文を強制配置
   if(MathAbs(total_net) > g_max_net_position_imbalance)
   {
      double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      
      if(total_net > g_max_net_position_imbalance)
      {
         // ロング過多 → ショート注文を強制配置
         position_entry_with_sltp(ORDER_TYPE_SELL_LIMIT, current_price + 50 * _Point);
         
         if(!MQLInfoInteger(MQL_OPTIMIZATION))
         {
            Print("★バランス調整: ロング過多（+", total_net, "）のためショート注文を強制配置");
         }
      }
      else if(total_net < -g_max_net_position_imbalance)
      {
         // ショート過多 → ロング注文を強制配置
         position_entry_with_sltp(ORDER_TYPE_BUY_LIMIT, current_price - 50 * _Point);
         
         if(!MQLInfoInteger(MQL_OPTIMIZATION))
         {
            Print("★バランス調整: ショート過多（", total_net, "）のためロング注文を強制配置");
         }
      }
   }
}

//+------------------------------------------------------------------+
//| グリッド処理                                                     |
//+------------------------------------------------------------------+
void ProcessOptimizedGridOrders()
{
   if(use_order_stop_filter && order_stop_active)
      return;
   
   int current_positions = 0;
   for(int i = 0; i < PositionsTotal(); i++) {
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      current_positions++;
   }
   
   if(current_positions >= max_total_positions) return;
   
   double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   
   double range_buffer = GetPriceThreshold(current_price) * 2.5;
   if(current_price > upper_price + range_buffer || 
      current_price < lower_price - range_buffer) return;
   
   // ネットポジション計算
   int current_net = CalculateNetPosition();
   int pending_net = CalculatePendingNetPosition();
   
   int closest_grid = FindClosestGridLevel(current_price);
   int check_range = MathMin(2, effective_grid_count / 3);
   
   for(int offset = -check_range; offset <= check_range; offset++) {
      int grid_index = closest_grid + offset;
      if(grid_index < 0 || grid_index >= effective_grid_count) continue;
      
      double grid_price = price_array[grid_index];
      
      double min_distance = GetPriceThreshold(current_price) * 0.83;
      if(MathAbs(current_price - grid_price) < min_distance) continue;
      
      if(!checkPositionLightweight(grid_price) || 
         !checkOrderLightweight(grid_price)) continue;
      
      market_neutral_grid_order(grid_price, current_net, pending_net);
   }
   
   // バランス調整注文
   PlaceBalancingOrders(current_net, pending_net);
}

int FindClosestGridLevel(double current_price)
{
   if(effective_grid_count <= 0) return 0;
   if(current_price >= upper_price) return 0;
   if(current_price <= lower_price) return effective_grid_count - 1;
   
   double price_ratio = (upper_price - current_price) / (upper_price - lower_price);
   int estimated_index = (int)(price_ratio * (effective_grid_count - 1));
   
   return MathMax(0, MathMin(estimated_index, effective_grid_count - 1));
}

bool checkPositionLightweight(double price)
{
   int positions_to_check = MathMin(max_positions_check, PositionsTotal());
   double threshold = GetPriceThreshold(price);
   
   for(int i = PositionsTotal() - positions_to_check; i < PositionsTotal(); i++) {
      if(i < 0) continue;
      ulong ticket = PositionGetTicket(i);
      if(ticket <= 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      if(MathAbs(PositionGetDouble(POSITION_PRICE_OPEN) - price) <= threshold) 
         return false;
   }
   return true;
}

bool checkOrderLightweight(double price)
{
   int orders_to_check = MathMin(max_orders_check, OrdersTotal());
   double threshold = GetPriceThreshold(price);
   
   for(int i = OrdersTotal() - orders_to_check; i < OrdersTotal(); i++) {
      if(i < 0) continue;
      ulong ticket = OrderGetTicket(i);
      if(ticket <= 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != MagicNumber) continue;
      if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN) - price) <= threshold) 
         return false;
   }
   return true;
}

void market_neutral_grid_order(double price, int current_net, int pending_net)
{
   double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   
   bool can_place_long = ShouldPlaceLongOrder(current_net, pending_net);
   bool can_place_short = ShouldPlaceShortOrder(current_net, pending_net);
   
   // 中立範囲内なら両方向配置可能
   if(can_place_long && can_place_short)
   {
      // 価格位置に応じて適切な注文タイプを選択
      if(current_price < price)
      {
         // 現在価格より上のグリッド → BUY_STOP と SELL_LIMIT
         position_entry_with_sltp(ORDER_TYPE_BUY_STOP, price);
         position_entry_with_sltp(ORDER_TYPE_SELL_LIMIT, price);
      }
      else
      {
         // 現在価格より下のグリッド → BUY_LIMIT と SELL_STOP
         position_entry_with_sltp(ORDER_TYPE_BUY_LIMIT, price);
         position_entry_with_sltp(ORDER_TYPE_SELL_STOP, price);
      }
   }
   // ロングのみ許可（ショート過多）
   else if(can_place_long && !can_place_short)
   {
      if(current_price < price)
         position_entry_with_sltp(ORDER_TYPE_BUY_STOP, price);
      else
         position_entry_with_sltp(ORDER_TYPE_BUY_LIMIT, price);
   }
   // ショートのみ許可（ロング過多）
   else if(!can_place_long && can_place_short)
   {
      if(current_price > price)
         position_entry_with_sltp(ORDER_TYPE_SELL_STOP, price);
      else
         position_entry_with_sltp(ORDER_TYPE_SELL_LIMIT, price);
   }
}

void position_entry_with_sltp(ENUM_ORDER_TYPE order_type, double price)
{
   if(lots < SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN))
      return;
   
   MqlTradeRequest req = {};
   MqlTradeResult res = {};

   double current_atr = getATRValue(0);
   double sl_distance = current_atr * sl_atr_multiplier;
   double tp_distance = sl_distance / GetSLTPRatio();

   if(order_type == ORDER_TYPE_BUY_LIMIT || order_type == ORDER_TYPE_BUY_STOP) {
      req.tp = price + tp_distance;
      if(use_stoploss) req.sl = price - sl_distance;
   } else {
      req.tp = price - tp_distance;
      if(use_stoploss) req.sl = price + sl_distance;
   }

   req.action = TRADE_ACTION_PENDING;
   req.symbol = _Symbol;
   req.volume = lots;
   req.price = price;
   req.type = order_type;
   req.deviation = slippage;
   req.magic = MagicNumber;
   req.comment = "Grid";
   req.type_filling = input_filling_mode;

   if(!OrderSend(req, res))
   {
      // 最適化中はログ出力を抑制
      if(!MQLInfoInteger(MQL_OPTIMIZATION))
      {
         Print("注文エラー [", EnumToString(order_type), " @", price, "]: ", 
               res.retcode, " - ", res.comment);
      }
   }
}

void order_delete(ulong ticket)
{
   MqlTradeRequest req = {};
   MqlTradeResult res = {};
   req.action = TRADE_ACTION_REMOVE;
   req.magic = MagicNumber;
   req.order = ticket;
   
   if(!OrderSend(req, res))
   {
      // 最適化中はログ出力を抑制
      if(!MQLInfoInteger(MQL_OPTIMIZATION))
      {
         Print("注文削除エラー [Ticket:", ticket, "]: ", 
               res.retcode, " - ", res.comment);
      }
   }
}

void order_all_delete()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--) {
      ulong ticket = OrderGetTicket(i);
      if(ticket > 0 && OrderGetString(ORDER_SYMBOL) == _Symbol && 
         OrderGetInteger(ORDER_MAGIC) == MagicNumber)
         order_delete(ticket);
   }
}

void PerformBufferCleanup()
{
   if(TimeCurrent() - last_buffer_cleanup < buffer_cleanup_hours * 3600) return;
   
   if(main_ma_handle != INVALID_HANDLE) {
      IndicatorRelease(main_ma_handle);
      main_ma_handle = iMA(_Symbol, input_ma_timeframe, input_ma_period, 
                           0, input_ma_method, input_ma_price);
   }
   
   if(rsi_handle != INVALID_HANDLE) {
      IndicatorRelease(rsi_handle);
      rsi_handle = iRSI(_Symbol, input_rsi_timeframe, input_rsi_period, 
                        input_ma_price);
   }
   
   if(short_rsi_handle != INVALID_HANDLE) {
      IndicatorRelease(short_rsi_handle);
      short_rsi_handle = iRSI(_Symbol, input_short_rsi_timeframe, 
                              input_short_rsi_period, input_ma_price);
   }
   
   if(atr_handle != INVALID_HANDLE) {
      IndicatorRelease(atr_handle);
      atr_handle = iATR(_Symbol, atr_timeframe, atr_period);
   }
   
   if(ma_center_handle != INVALID_HANDLE && range_method == METHOD_MA_ATR_BAND) {
      IndicatorRelease(ma_center_handle);
      ma_center_handle = iMA(_Symbol, ma_center_timeframe, ma_center_period, 
                             0, ma_center_method, ma_center_price);
   }
   
   if(filter_ma_handle != INVALID_HANDLE && use_order_stop_filter) {
      IndicatorRelease(filter_ma_handle);
      filter_ma_handle = iMA(_Symbol, filter_ma_timeframe, filter_ma_period, 
                          0, MODE_SMA, PRICE_CLOSE);
   }
   
   Sleep(100);  
   last_buffer_cleanup = TimeCurrent();
}

//+------------------------------------------------------------------+
//| OnTester Phase 1（コア最適化・既存ロジック）                    |
//+------------------------------------------------------------------+
double OnTester_PhaseOne()
{
#ifdef USE_EVALUATION_MODULES
   // ========== 評価モジュール使用版 ==========
   
   // モード排他チェック
   int active_modes = 0;
   if(UseCoherenceCheck) active_modes++;
   if(UseRobustnessTest) active_modes++;
   if(UseHybridMode) active_modes++;
   
   if(active_modes > 1) {
      Print("エラー: 複数の評価モードが有効です");
      return 0;
   }
   
   // === ハイブリッドモード ===
   if(UseHybridMode)
   {
      double robustScore = Grid_RobustnessTestOnTester();
      if(robustScore <= 0) return 0;
      
      double coherencePenalty = CalculateCoherencePenalty();
      double coherenceWeight = 0.5;
      double finalPenalty = 1.0 - ((1.0 - coherencePenalty) * coherenceWeight);
      
      return robustScore * finalPenalty;
   }
   
   // === ロバストテストのみ ===
   if(UseRobustnessTest)
   {
      return Grid_RobustnessTestOnTester();
   }
   
   // === 整合性チェックのみ ===
   if(UseCoherenceCheck)
   {
      return CoherenceCheckOnTester();
   }
   
   // === シンプルDD極小化（デフォルト・両建て対応版） ===
   double trades = TesterStatistics(STAT_TRADES);
   if(trades < 20) return 0;
   
   double profit = TesterStatistics(STAT_PROFIT);
   if(profit <= 0) return 0;
   
   double max_dd = TesterStatistics(STAT_EQUITY_DD_RELATIVE);
   if(max_dd < 0.1) return 0;
   
   double dd_score;
   if(max_dd < 2.0)       dd_score = 100000.0;
   else if(max_dd < 3.0)  dd_score = 50000.0;
   else if(max_dd < 5.0)  dd_score = 10000.0;
   else if(max_dd < 8.0)  dd_score = 2000.0;
   else if(max_dd < 12.0) dd_score = 1000.0;
   else if(max_dd < 15.0) dd_score = 500.0;
   else                   dd_score = 100.0;
   
   // グリッド特有：取引の一貫性（両建て版は取引数が増えるため閾値調整）
   double consistency_score = 1.0;
   if(trades > 50 && trades < 400) {
      consistency_score = 1.2;
   } else if(trades >= 400) {
      consistency_score = 0.8;
   } else if(trades < 30) {
      consistency_score = 0.9;  // 取引数が少なすぎる場合も減点
   }
   
   // 利益効率（両建てはスプレッドコスト2倍なので調整）
   double profit_per_trade = profit / trades;
   double efficiency_score = MathSqrt(MathAbs(profit_per_trade) / 8.0);  // 10.0から8.0に調整
   efficiency_score = MathMin(efficiency_score, 2.0);
   
   // 安定性
   double gross_profit = TesterStatistics(STAT_GROSS_PROFIT);
   double gross_loss = TesterStatistics(STAT_GROSS_LOSS);
   double pf = (gross_loss != 0) ? gross_profit / MathAbs(gross_loss) : 1.0;
   
   double stability_score;
   if(pf < 1.0)           stability_score = 0.3;
   else if(pf < 1.2)      stability_score = 0.6;
   else if(pf < 1.5)      stability_score = 1.0;
   else if(pf < 2.0)      stability_score = 0.9;
   else                   stability_score = 0.7;
   
   // バランスDD考慮
   double balance_dd = TesterStatistics(STAT_BALANCEDD_PERCENT);
   double balance_penalty = 1.0;
   if(balance_dd > 30.0)       balance_penalty = 0.5;
   else if(balance_dd > 20.0)  balance_penalty = 0.7;
   else if(balance_dd > 15.0)  balance_penalty = 0.85;
   
   double base_score = dd_score;
   double complexity_bonus = 
      consistency_score * 0.2 +
      efficiency_score * 0.1 +
      stability_score * 0.1 +
      balance_penalty * 0.05;
   
   double profit_bonus = MathSqrt(profit / 1000.0);
   
   return base_score * (0.55 + complexity_bonus) * profit_bonus;

#else
   // ========== 評価モジュールなし版（実運用・シンプルテスト用・両建て対応版） ==========
   
   double trades = TesterStatistics(STAT_TRADES);
   if(trades < 20) return 0;
   
   double profit = TesterStatistics(STAT_PROFIT);
   if(profit <= 0) return 0;
   
   double max_dd = TesterStatistics(STAT_EQUITY_DD_RELATIVE);
   if(max_dd < 0.1) return 0;
   
   double dd_score;
   if(max_dd < 2.0)       dd_score = 100000.0;
   else if(max_dd < 3.0)  dd_score = 50000.0;
   else if(max_dd < 5.0)  dd_score = 10000.0;
   else if(max_dd < 8.0)  dd_score = 2000.0;
   else if(max_dd < 12.0) dd_score = 1000.0;
   else if(max_dd < 15.0) dd_score = 500.0;
   else                   dd_score = 100.0;
   
   double consistency_score = 1.0;
   if(trades > 50 && trades < 400) {
      consistency_score = 1.2;
   } else if(trades >= 400) {
      consistency_score = 0.8;
   } else if(trades < 30) {
      consistency_score = 0.9;
   }
   
   double profit_per_trade = profit / trades;
   double efficiency_score = MathSqrt(MathAbs(profit_per_trade) / 8.0);
   efficiency_score = MathMin(efficiency_score, 2.0);
   
   double gross_profit = TesterStatistics(STAT_GROSS_PROFIT);
   double gross_loss = TesterStatistics(STAT_GROSS_LOSS);
   double pf = (gross_loss != 0) ? gross_profit / MathAbs(gross_loss) : 1.0;
   
   double stability_score;
   if(pf < 1.0)           stability_score = 0.3;
   else if(pf < 1.2)      stability_score = 0.6;
   else if(pf < 1.5)      stability_score = 1.0;
   else if(pf < 2.0)      stability_score = 0.9;
   else                   stability_score = 0.7;
   
   double balance_dd = TesterStatistics(STAT_BALANCEDD_PERCENT);
   double balance_penalty = 1.0;
   if(balance_dd > 30.0)       balance_penalty = 0.5;
   else if(balance_dd > 20.0)  balance_penalty = 0.7;
   else if(balance_dd > 15.0)  balance_penalty = 0.85;
   
   double base_score = dd_score;
   double complexity_bonus = 
      consistency_score * 0.2 +
      efficiency_score * 0.1 +
      stability_score * 0.1 +
      balance_penalty * 0.05;
   
   double profit_bonus = MathSqrt(profit / 1000.0);
   
   return base_score * (0.55 + complexity_bonus) * profit_bonus;
   
#endif
}

//+------------------------------------------------------------------+
//| OnTester Phase 2（皮むき最適化・DD乖離評価版）                  |
//+------------------------------------------------------------------+
double OnTester_PhaseTwo()
{
   double trades = TesterStatistics(STAT_TRADES);
   if(trades < 20) return 0;
   
   double profit = TesterStatistics(STAT_PROFIT);
   if(profit <= 0) return 0;
   
   double equity_dd = TesterStatistics(STAT_EQUITY_DD_RELATIVE);
   if(equity_dd < 0.1) return 0;
   
   // === DD基本スコア（第2段階は利益無視・DD改善重視） ===
   double dd_score;
   if(equity_dd < 2.0)       dd_score = 100000.0;
   else if(equity_dd < 3.0)  dd_score = 50000.0;
   else if(equity_dd < 5.0)  dd_score = 10000.0;
   else if(equity_dd < 8.0)  dd_score = 2000.0;
   else if(equity_dd < 12.0) dd_score = 1000.0;
   else if(equity_dd < 15.0) dd_score = 500.0;
   else                      dd_score = 100.0;
   
   // === DD乖離スコア（新規・重要！） ===
   double balance_dd = TesterStatistics(STAT_BALANCEDD_PERCENT);
   double equity_dd_pct = TesterStatistics(STAT_EQUITYDD_PERCENT);
   double dd_gap = MathAbs(equity_dd_pct - balance_dd);
   
   double dd_gap_score = 1.0;
   
   // フィルター無効（乖離が小さすぎる）
   if(dd_gap < InpDDGapAcceptMin)
   {
      dd_gap_score = InpDDGapBadPenalty;
      // 「フィルター使っているのに機能していない」
      if(!MQLInfoInteger(MQL_OPTIMIZATION))
      {
         Print("[Phase2] DD乖離が小さすぎる: ", NormalizeDouble(dd_gap, 2), 
               "% < ", InpDDGapAcceptMin, "% → ペナルティ ", InpDDGapBadPenalty);
      }
   }
   // フィルター過剰（乖離が大きすぎる）
   else if(dd_gap > InpDDGapAcceptMax)
   {
      dd_gap_score = InpDDGapBadPenalty * 1.2;  // 小さすぎるよりはマシ
      // 「含み損依存になっている」
      if(!MQLInfoInteger(MQL_OPTIMIZATION))
      {
         Print("[Phase2] DD乖離が大きすぎる: ", NormalizeDouble(dd_gap, 2), 
               "% > ", InpDDGapAcceptMax, "% → ペナルティ ", InpDDGapBadPenalty * 1.2);
      }
   }
   // 理想範囲（フィルターが健全に機能）
   else if(dd_gap >= InpDDGapIdealMin && dd_gap <= InpDDGapIdealMax)
   {
      dd_gap_score = InpDDGapIdealBonus;
      // 「フィルターが適切に機能している」
      if(!MQLInfoInteger(MQL_OPTIMIZATION))
      {
         Print("[Phase2] DD乖離が理想範囲: ", NormalizeDouble(dd_gap, 2), 
               "% → ボーナス ", InpDDGapIdealBonus);
      }
   }
   // 許容範囲（まあまあ）
   else
   {
      dd_gap_score = 1.0;
      if(!MQLInfoInteger(MQL_OPTIMIZATION))
      {
         Print("[Phase2] DD乖離が許容範囲: ", NormalizeDouble(dd_gap, 2), 
               "% → 標準評価");
      }
   }
   
   // === 取引数スコア（フィルターで極端に減りすぎないように） ===
   double trade_score = 1.0;
   if(trades < 30)
   {
      trade_score = 0.7;  // フィルターが強すぎて取引が減りすぎ
   }
   else if(trades > 200)
   {
      trade_score = 0.9;  // フィルターが弱すぎて取引が減らない
   }
   
   // === 総合スコア（第2段階は利益無視・DD改善とDD乖離のみ評価） ===
   return dd_score * dd_gap_score * trade_score;
}

//+------------------------------------------------------------------+
//| OnTester関数（メインハンドラー）                                 |
//+------------------------------------------------------------------+
double OnTester()
{
   // === 第2段階（皮むき）モード判定 ===
   if(IsPhaseTwo)
   {
      return OnTester_PhaseTwo();
   }
   
   // === 第1段階（コア最適化）モード ===
   return OnTester_PhaseOne();
}
//+------------------------------------------------------------------+
//| 初期化                                                           |
//+------------------------------------------------------------------+
int OnInit()
{
   Print("=== ヘッジ型グリッドEA v2.0 初期化 ===");
   
   // 最大ネットポジション偏り計算（奇数なら切り捨て）
   g_max_net_position_imbalance = (max_total_positions / 2);
   
#ifdef USE_EVALUATION_MODULES
   if(UseHybridMode)
      Print("評価: ハイブリッド");
   else if(UseRobustnessTest)
      Print("評価: ロバスト");
   else if(UseCoherenceCheck)
      Print("評価: 整合性");
   else
      Print("評価: DD極小化");
   
   if(UseRobustnessTest || UseHybridMode)
   {
      Grid_InitializeRobustnessTest();
   }
#else
   Print("評価: 実運用モード（評価モジュールなし）");
#endif
   
   atr_handle = iATR(_Symbol, atr_timeframe, atr_period);
   if(atr_handle == INVALID_HANDLE) return INIT_FAILED;
   
   if(use_order_stop_filter)
   {
      filter_ma_handle = iMA(_Symbol, filter_ma_timeframe, filter_ma_period, 
                             0, MODE_SMA, PRICE_CLOSE);
      if(filter_ma_handle == INVALID_HANDLE) return INIT_FAILED;
   }
   
   if(range_method == METHOD_MA_ATR_BAND) {
      ma_center_handle = iMA(_Symbol, ma_center_timeframe, ma_center_period, 
                             0, MODE_SMA, PRICE_CLOSE);
      if(ma_center_handle == INVALID_HANDLE) return INIT_FAILED;
   }
   
   ArrayResize(price_array, max_grid_count);
   
   if(!GetHighLowPrices()) return INIT_FAILED;
   CalculateGridPrices();
   
   if(range_method == METHOD_CANDLESTICK)
      last_grid_update = iTime(_Symbol, input_timeframe, 0);
   else
      last_grid_update = iTime(_Symbol, ma_center_timeframe, 0);
   
   last_m1_bar_time = iTime(_Symbol, PERIOD_M1, 0);
   last_lightweight_tick = TimeCurrent();
   last_buffer_cleanup = TimeCurrent();
   
   Print("=== 初期化完了: グリッド数=", effective_grid_count, " 最大ネットポジション偏り=±", g_max_net_position_imbalance, " ===");
   
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| 終了処理                                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   order_all_delete();
   
#ifdef USE_EVALUATION_MODULES
   if(UseRobustnessTest || UseHybridMode)
   {
      Grid_DeinitializeRobustnessTest();
   }
#endif
   
   if(atr_handle != INVALID_HANDLE) IndicatorRelease(atr_handle);
   if(ma_center_handle != INVALID_HANDLE) IndicatorRelease(ma_center_handle);
   if(filter_ma_handle != INVALID_HANDLE) IndicatorRelease(filter_ma_handle);
   
   ArrayFree(price_array);
}

void OnTick()
{
   datetime current_time = TimeCurrent();
   datetime current_m1_time = iTime(_Symbol, PERIOD_M1, 0);
   
   if(current_m1_time > last_m1_bar_time) {
      last_m1_bar_time = current_m1_time;
      
      UpdateDeviationFilters();
      CheckAndUpdateGrid();
      PerformBufferCleanup();
   }
   
   if(current_time - last_lightweight_tick >= lightweight_tick_interval) {
      last_lightweight_tick = current_time;
      ProcessOptimizedGridOrders();
   }
}

void CheckAndUpdateGrid()
{
   datetime current_bar_time;
   
   if(range_method == METHOD_CANDLESTICK)
      current_bar_time = iTime(_Symbol, input_timeframe, 0);
   else
      current_bar_time = iTime(_Symbol, ma_center_timeframe, 0);
   
   if(current_bar_time > last_grid_update) {
      order_all_delete();
      if(GetHighLowPrices()) CalculateGridPrices();
      last_grid_update = current_bar_time;
   }
}
//+------------------------------------------------------------------+
