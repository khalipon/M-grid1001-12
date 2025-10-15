//+------------------------------------------------------------------+
//|                                     MA_Grid_Strategy_Statistical |
//|                                      Copyright 2025, YourCompany |
//|                                         http://www.yourcompany.jp|
//+------------------------------------------------------------------+
#include "RobustnessTest06.mqh"  // コメントアウト=OFF, 外す=ON

input ENUM_TIMEFRAMES input_timeframe = PERIOD_H8;   // 価格の上限・下限を計算する時間足
input int input_bars_count = 15;                     // 価格の上限・下限の計算に使用する過去のローソク足の本数
input int input_honsuu = 30;                         // グリッドの分割数（エントリーポイントの数）

// グリッド方向判定方法の選択
input group "---------- Grid Direction Settings ----------"
enum DIRECTION_METHOD {
    METHOD_MA,      // 移動平均線ベース
    METHOD_RSI      // RSIベース
};
input DIRECTION_METHOD direction_method = METHOD_RSI;   // グリッド方向判定方法

// 移動平均線の設定
input ENUM_TIMEFRAMES input_ma_timeframe = PERIOD_H12;  // 移動平均線を計算する時間足
input int input_ma_period = 30;                        // 移動平均線の期間
input ENUM_MA_METHOD input_ma_method = MODE_SMA;       // 移動平均線の計算方法（SMA=単純、EMA=指数、SMMA=平滑、LWMA=加重）
input ENUM_APPLIED_PRICE input_ma_price = PRICE_CLOSE; // 移動平均線の計算に使用する価格（始値/高値/安値/終値）

// RSI設定
input ENUM_TIMEFRAMES input_rsi_timeframe = PERIOD_M15; // RSIを計算する時間足
input int input_rsi_period = 13;                      // RSI期間
input double rsi_oversold = 45.0;                     // RSI買われすぎレベル（この以下でロングバイアス）
input double rsi_overbought = 80.0;                   // RSI売られすぎレベル（この以上でショートバイアス）

// タイムブレーカーオプション
input bool use_time_breaker = true;                   // タイムブレーカーを使用する
input int max_position_hours = 145;                   // ポジション保有の最大時間（時間）
input int new_order_suspension_days = 7;             // 新規注文停止期間（日数）

// 統計的SL調整パラメータ（最適化対象）
input group "---------- Statistical SL Parameters ----------"
input double h4_weight = 0.5;                        // H4時間軸の重み（0.0-1.0）
input double m30_weight = 0.35;                       // M30時間軸の重み（0.0-1.0）
input int ma_slope_lookback = 9;                     // MA傾き判定期間（バー数）
input double ma_slope_threshold = 40.0;              // MA傾き判定閾値（ポイント）
input int volatility_period = 20;                    // ボラティリティ計算期間
input double high_volatility_threshold = 2.6;        // 高ボラティリティ判定値（%）
input double extreme_danger_threshold = 0.7;         // 極度危険判定値（即座損切り）
input double high_danger_threshold = 0.4;            // 高危険判定値（トレーリング）
input double favorable_threshold = 0.6;              // 有利判定値（積極的SLTP）
input double defensive_sl_multiplier = 0.6;          // 防御的SL倍率
input double aggressive_tp_multiplier = 1.9;         // 積極的TP倍率
input int trail_step_points = 60;                   // トレーリング刻み幅（ポイント）
input int trail_start_profit = 165;                  // トレーリング開始利益（ポイント）

// 取引基本設定
input int MagicNumber = 123;                          // このEAの注文を識別するための番号
input double lots = 0.02;                             // 1回の取引で使用するロットサイズ
input int slippage = 10;                              // 注文執行時の価格変動の許容範囲（ポイント）
input bool use_stoploss = true;                       // ストップロスを使用する
input int stoploss = 1600;                            // 損切り値（ポイント単位）
input int takeprofit = 780;                           // 利益確定値（ポイント単位）
input int priceThreshold = 120;                       // 同じ価格付近に再度注文を出すための最小価格差（ポイント単位）

// 注文約定方法の設定
input ENUM_ORDER_TYPE_FILLING input_filling_mode = ORDER_FILLING_FOK;  // 注文約定方法

//+------------------------------------------------------------------+
//| 統計的SL用の列挙型と構造体                                       |
//+------------------------------------------------------------------+
enum MA_STATE {
    MA_RISING,       // 上昇
    MA_FALLING,      // 下降  
    MA_SIDEWAYS      // 横ばい
};

enum TREND_DIRECTION {
    TREND_BULLISH = 1,    // 強気
    TREND_BEARISH = -1,   // 弱気
    TREND_NEUTRAL = 0     // 中立
};

enum SL_ACTION {
    SL_IMMEDIATE_CUT,      // 即座損切り（市場が非常に不利）
    SL_TRAIL_TIGHT,        // タイトトレーリング（段階的撤退）
    SL_NEW_DEFENSIVE,      // 新規防御的SLTP（やや不利）
    SL_MAINTAIN,          // 現状維持
    SL_NEW_AGGRESSIVE,     // 新規積極的SLTP（やや有利）
    SL_TRAIL_PROFIT       // 利益トレーリング（非常に有利）
};

struct MarketCondition {
    // H4状態
    MA_STATE h4_fast_state;      // 9MA状態
    MA_STATE h4_mid_state;       // 30MA状態  
    MA_STATE h4_slow_state;      // 50MA状態
    TREND_DIRECTION h4_trend;    // H4総合トレンド
    
    // M30状態
    MA_STATE m30_fast_state;     // 9MA状態
    MA_STATE m30_mid_state;      // 30MA状態
    MA_STATE m30_slow_state;     // 50MA状態
    TREND_DIRECTION m30_trend;   // M30総合トレンド
    
    // ボラティリティ
    double current_volatility;   // 現在のボラティリティ
    bool is_high_volatility;     // 高ボラティリティフラグ
    
    // 統合判定
    TREND_DIRECTION overall_trend; // 総合トレンド判定
    double confidence_score;       // 信頼度スコア（0.0-1.0）
    
    // コピーコンストラクタ追加（警告回避）
    MarketCondition() {}
    MarketCondition(const MarketCondition &other) {
        h4_fast_state = other.h4_fast_state;
        h4_mid_state = other.h4_mid_state;
        h4_slow_state = other.h4_slow_state;
        h4_trend = other.h4_trend;
        m30_fast_state = other.m30_fast_state;
        m30_mid_state = other.m30_mid_state;
        m30_slow_state = other.m30_slow_state;
        m30_trend = other.m30_trend;
        current_volatility = other.current_volatility;
        is_high_volatility = other.is_high_volatility;
        overall_trend = other.overall_trend;
        confidence_score = other.confidence_score;
    }
};

struct SLStatisticsData {
    int total_cases;                     // 総ケース数
    int successful_cases;                // 成功ケース数
    double total_return;                 // 総リターン
    double win_rate;                     // 勝率
    double expected_return;              // 期待リターン
    datetime last_update;                // 最終更新日時
};

//+------------------------------------------------------------------+
//| グローバル変数                                                    |
//+------------------------------------------------------------------+
double price_array[];        // グリッド価格を保存する配列
double upper_price;          // 計算された価格範囲の上限（期間内の最高値）
double lower_price;          // 計算された価格範囲の下限（期間内の最安値）

// 時間管理用の変数
datetime last_grid_update = 0;  // 最後にグリッドを更新した時間
datetime order_suspension_until = 0; // この時間までの新規注文停止
ulong breaker_trigger_ticket = 0;  // ブレーカー発動の原因となったポジションのチケット番号

// インジケーターハンドル
int main_ma_handle = INVALID_HANDLE;  // メインMAハンドル
int rsi_handle = INVALID_HANDLE;      // RSIハンドル

// 統計的SL用ハンドル
int g_h4_fast_handle = INVALID_HANDLE;
int g_h4_mid_handle = INVALID_HANDLE;
int g_h4_slow_handle = INVALID_HANDLE;
int g_m30_fast_handle = INVALID_HANDLE;
int g_m30_mid_handle = INVALID_HANDLE;
int g_m30_slow_handle = INVALID_HANDLE;

// 統計データ
SLStatisticsData g_statistics[16]; // 市場条件パターン別統計（2^4パターン）

// インジケーター値キャッシュ
struct IndicatorCache {
    datetime last_tick_time;
    double ma_value;
    double rsi_value;
    bool ma_valid;
    bool rsi_valid;
};
IndicatorCache g_indicator_cache;

//+------------------------------------------------------------------+
//| 指定期間の最高値と最安値を取得する関数                          |
//+------------------------------------------------------------------+
bool GetHighLowPrices()
  {
   double high_array[];
   double low_array[];
   
   // 利用可能なバーの数を確認
   long available_bars = SeriesInfoInteger(_Symbol, input_timeframe, SERIES_BARS_COUNT);
   int bars_to_copy = MathMin(input_bars_count, (int)available_bars);
   
   if(bars_to_copy < 2)
     {
      Print("利用可能なバーが不足しています。最低2本のバーが必要です。利用可能: ", available_bars);
      return false;
     }
   
   // 配列のサイズ設定
   ArrayResize(high_array, bars_to_copy);
   ArrayResize(low_array, bars_to_copy);
   
   // 高値と安値を取得
   if(CopyHigh(_Symbol, input_timeframe, 0, bars_to_copy, high_array) != bars_to_copy)
     {
      Print("高値データの取得に失敗しました");
      return false;
     }
   
   if(CopyLow(_Symbol, input_timeframe, 0, bars_to_copy, low_array) != bars_to_copy)
     {
      Print("安値データの取得に失敗しました");
      return false;
     }
   
   // 最高値と最安値を計算
   upper_price = high_array[ArrayMaximum(high_array, 0, WHOLE_ARRAY)];
   lower_price = low_array[ArrayMinimum(low_array, 0, WHOLE_ARRAY)];
   
   Print("期間内の最高値: ", upper_price, "、最安値: ", lower_price, " (利用バー数: ", bars_to_copy, ")");
   return true;
  }

//+------------------------------------------------------------------+
//| グリッド価格を計算して配列を更新する関数                        |
//+------------------------------------------------------------------+
void CalculateGridPrices()
  {
   // グリッド価格の配列を設定
   ArrayResize(price_array, input_honsuu);
   double step_size = (upper_price - lower_price) / (input_honsuu - 1);

   for(int i = 0; i < input_honsuu; i++)
     {
      price_array[i] = NormalizeDouble(upper_price - i * step_size, _Digits);
     }
  }

//+------------------------------------------------------------------+
//| 初期化関数                                                        |
//+------------------------------------------------------------------+
int OnInit()
{
   // 最高値と最安値を取得
   if(!GetHighLowPrices())
     {
      return(INIT_FAILED);
     }
     
   // グリッド価格の計算
   CalculateGridPrices();
   
   // 初期化時に現在の時間を記録
   last_grid_update = iTime(_Symbol, input_timeframe, 0);
   
   // メインMAインジケーターハンドルの作成
   main_ma_handle = iMA(_Symbol, input_ma_timeframe, input_ma_period, 0, input_ma_method, input_ma_price);
   if(main_ma_handle == INVALID_HANDLE)
     {
      Print("MA インジケーターの作成に失敗しました");
      return(INIT_FAILED);
     }
   
   // RSIインジケーターハンドルの作成
   rsi_handle = iRSI(_Symbol, input_rsi_timeframe, input_rsi_period, input_ma_price);
   if(rsi_handle == INVALID_HANDLE)
     {
      Print("RSI インジケーターの作成に失敗しました");
      return(INIT_FAILED);
     }
   
   // 統計的SL用MAハンドルの作成
   g_h4_fast_handle = iMA(_Symbol, PERIOD_H4, 9, 0, MODE_SMA, PRICE_CLOSE);
   g_h4_mid_handle = iMA(_Symbol, PERIOD_H4, 30, 0, MODE_SMA, PRICE_CLOSE);
   g_h4_slow_handle = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_SMA, PRICE_CLOSE);
   
   g_m30_fast_handle = iMA(_Symbol, PERIOD_M30, 9, 0, MODE_SMA, PRICE_CLOSE);
   g_m30_mid_handle = iMA(_Symbol, PERIOD_M30, 30, 0, MODE_SMA, PRICE_CLOSE);
   g_m30_slow_handle = iMA(_Symbol, PERIOD_M30, 50, 0, MODE_SMA, PRICE_CLOSE);
   
   // ハンドル作成確認
   if(g_h4_fast_handle == INVALID_HANDLE || g_h4_mid_handle == INVALID_HANDLE || 
      g_h4_slow_handle == INVALID_HANDLE || g_m30_fast_handle == INVALID_HANDLE ||
      g_m30_mid_handle == INVALID_HANDLE || g_m30_slow_handle == INVALID_HANDLE)
     {
      Print("統計的SL用MAインジケーターの作成に失敗しました");
      return(INIT_FAILED);
     }
   
   // 統計データ初期化
   for(int i = 0; i < 16; i++)
     {
      g_statistics[i].total_cases = 0;
      g_statistics[i].successful_cases = 0;
      g_statistics[i].total_return = 0.0;
      g_statistics[i].win_rate = 0.0;
      g_statistics[i].expected_return = 0.0;
      g_statistics[i].last_update = 0;
     }
   
   // インジケーターキャッシュ初期化
   g_indicator_cache.last_tick_time = 0;
   g_indicator_cache.ma_value = 0.0;
   g_indicator_cache.rsi_value = 0.0;
   g_indicator_cache.ma_valid = false;
   g_indicator_cache.rsi_valid = false;
   
   Print("EA初期化完了: ", TimeToString(TimeCurrent()));
   Print("グリッド方向判定: ", direction_method == METHOD_MA ? "移動平均線ベース" : "RSIベース");
   if(direction_method == METHOD_MA)
     {
      Print("MA設定: ", EnumToString(input_ma_timeframe), " ", input_ma_period, "期間");
     }
   else
     {
      Print("RSI設定: ", EnumToString(input_rsi_timeframe), " ", input_rsi_period, "期間, 売られすぎ:", rsi_oversold, ", 買われすぎ:", rsi_overbought);
     }
   Print("タイムブレーカー: ", use_time_breaker ? "有効" : "無効");
   Print("統計的SL機能: 有効 (H4重み:", h4_weight, ", M30重み:", m30_weight, ")");
   if(use_time_breaker)
     {
      Print("最大ポジション保有時間: ", max_position_hours, " 時間");
      Print("新規注文停止期間: ", new_order_suspension_days, " 日");
     }

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| 終了処理関数                                                      |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   // 全ての待機注文を削除
   order_all_delete();
   
   // インジケーターハンドルを解放
   if(main_ma_handle != INVALID_HANDLE) IndicatorRelease(main_ma_handle);
   if(rsi_handle != INVALID_HANDLE) IndicatorRelease(rsi_handle);
   if(g_h4_fast_handle != INVALID_HANDLE) IndicatorRelease(g_h4_fast_handle);
   if(g_h4_mid_handle != INVALID_HANDLE) IndicatorRelease(g_h4_mid_handle);
   if(g_h4_slow_handle != INVALID_HANDLE) IndicatorRelease(g_h4_slow_handle);
   if(g_m30_fast_handle != INVALID_HANDLE) IndicatorRelease(g_m30_fast_handle);
   if(g_m30_mid_handle != INVALID_HANDLE) IndicatorRelease(g_m30_mid_handle);
   if(g_m30_slow_handle != INVALID_HANDLE) IndicatorRelease(g_m30_slow_handle);
   
   // 終了理由を表示
   string reason_text;
   switch(reason)
     {
      case REASON_PROGRAM: reason_text = "プログラムからの呼び出し"; break;
      case REASON_REMOVE: reason_text = "チャートから削除"; break;
      case REASON_RECOMPILE: reason_text = "プログラムの再コンパイル"; break;
      case REASON_CHARTCHANGE: reason_text = "シンボルまたは時間足の変更"; break;
      case REASON_CHARTCLOSE: reason_text = "チャートが閉じられた"; break;
      case REASON_PARAMETERS: reason_text = "入力パラメータが変更された"; break;
      case REASON_ACCOUNT: reason_text = "別のアカウントが有効になった"; break;
      default: reason_text = "その他の理由"; break;
     }
   
   Print("EA終了: ", reason_text);
  }

//+------------------------------------------------------------------+
//| 移動平均線の値を取得する関数（キャッシュ対応）                   |
//+------------------------------------------------------------------+
double getMAValue(int shift)
  {
   if(main_ma_handle == INVALID_HANDLE)
     {
      Print("MAハンドルが無効です");
      return 0;
     }
   
   // shift=0の場合はキャッシュを使用
   datetime current_time = TimeCurrent();
   if(shift == 0 && g_indicator_cache.ma_valid && g_indicator_cache.last_tick_time == current_time)
     {
      return g_indicator_cache.ma_value;
     }
     
   double buffer[1];
   if(CopyBuffer(main_ma_handle, 0, shift, 1, buffer) != 1)
     {
      Print("MAデータの取得に失敗しました");
      return 0;
     }
   
   // shift=0の場合はキャッシュを更新
   if(shift == 0)
     {
      g_indicator_cache.ma_value = buffer[0];
      g_indicator_cache.ma_valid = true;
      g_indicator_cache.last_tick_time = current_time;
     }
   
   return buffer[0];
  }

//+------------------------------------------------------------------+
//| RSIの値を取得する関数（キャッシュ対応）                         |
//+------------------------------------------------------------------+
double getRSIValue(int shift)
  {
   if(rsi_handle == INVALID_HANDLE)
     {
      Print("RSIハンドルが無効です");
      return 50;
     }
   
   // shift=0の場合はキャッシュを使用
   datetime current_time = TimeCurrent();
   if(shift == 0 && g_indicator_cache.rsi_valid && g_indicator_cache.last_tick_time == current_time)
     {
      return g_indicator_cache.rsi_value;
     }
     
   double buffer[1];
   if(CopyBuffer(rsi_handle, 0, shift, 1, buffer) != 1)
     {
      Print("RSIデータの取得に失敗しました");
      return 50;
     }
   
   // shift=0の場合はキャッシュを更新
   if(shift == 0)
     {
      g_indicator_cache.rsi_value = buffer[0];
      g_indicator_cache.rsi_valid = true;
      g_indicator_cache.last_tick_time = current_time;
     }
   
   return buffer[0];
  }

//+------------------------------------------------------------------+
//| MA状態判定：上昇/下降/横ばい                                     |
//+------------------------------------------------------------------+
MA_STATE GetMAState(int ma_indicator_handle, int lookback_bars, double threshold) {
    double ma_current[1], ma_past[1];
    
    if(CopyBuffer(ma_indicator_handle, 0, 0, 1, ma_current) != 1) return MA_SIDEWAYS;
    if(CopyBuffer(ma_indicator_handle, 0, lookback_bars, 1, ma_past) != 1) return MA_SIDEWAYS;
    
    double slope = (ma_current[0] - ma_past[0]) / lookback_bars;
    double slope_points = slope / _Point;
    
    if(slope_points > threshold) return MA_RISING;
    if(slope_points < -threshold) return MA_FALLING;
    return MA_SIDEWAYS;
}

//+------------------------------------------------------------------+
//| トレンド方向判定：3本MAの関係                                   |
//+------------------------------------------------------------------+
TREND_DIRECTION GetTrendDirection(int fast_indicator_handle, int mid_indicator_handle, int slow_indicator_handle) {
    double fast[1], mid[1], slow[1];
    
    if(CopyBuffer(fast_indicator_handle, 0, 0, 1, fast) != 1) return TREND_NEUTRAL;
    if(CopyBuffer(mid_indicator_handle, 0, 0, 1, mid) != 1) return TREND_NEUTRAL;
    if(CopyBuffer(slow_indicator_handle, 0, 0, 1, slow) != 1) return TREND_NEUTRAL;
    
    // ゴールデンクロス状態
    if(fast[0] > mid[0] && mid[0] > slow[0]) return TREND_BULLISH;
    
    // デッドクロス状態  
    if(fast[0] < mid[0] && mid[0] < slow[0]) return TREND_BEARISH;
    
    return TREND_NEUTRAL;
}

//+------------------------------------------------------------------+
//| ボラティリティ計算                                               |
//+------------------------------------------------------------------+
double CalculateVolatility(int period) {
    double high[], low[];
    ArrayResize(high, period);
    ArrayResize(low, period);
    
    if(CopyHigh(_Symbol, PERIOD_H1, 0, period, high) != period) return 0;
    if(CopyLow(_Symbol, PERIOD_H1, 0, period, low) != period) return 0;
    
    double total_range = 0;
    for(int i = 0; i < period; i++) {
        total_range += (high[i] - low[i]);
    }
    
    double avg_range = total_range / period;
    double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    
    return (avg_range / current_price) * 100; // パーセンテージ
}

//+------------------------------------------------------------------+
//| 市場状態の総合判定                                               |
//+------------------------------------------------------------------+
void AnalyzeMarketCondition(MarketCondition &condition) {
    // H4状態分析
    condition.h4_fast_state = GetMAState(g_h4_fast_handle, ma_slope_lookback, ma_slope_threshold);
    condition.h4_mid_state = GetMAState(g_h4_mid_handle, ma_slope_lookback, ma_slope_threshold);
    condition.h4_slow_state = GetMAState(g_h4_slow_handle, ma_slope_lookback, ma_slope_threshold);
    condition.h4_trend = GetTrendDirection(g_h4_fast_handle, g_h4_mid_handle, g_h4_slow_handle);
    
    // M30状態分析
    condition.m30_fast_state = GetMAState(g_m30_fast_handle, ma_slope_lookback, ma_slope_threshold);
    condition.m30_mid_state = GetMAState(g_m30_mid_handle, ma_slope_lookback, ma_slope_threshold);
    condition.m30_slow_state = GetMAState(g_m30_slow_handle, ma_slope_lookback, ma_slope_threshold);
    condition.m30_trend = GetTrendDirection(g_m30_fast_handle, g_m30_mid_handle, g_m30_slow_handle);
    
    // ボラティリティ分析
    condition.current_volatility = CalculateVolatility(volatility_period);
    condition.is_high_volatility = condition.current_volatility > high_volatility_threshold;
    
    // 総合判定（重み付き）
    double h4_score = condition.h4_trend * h4_weight;
    double m30_score = condition.m30_trend * m30_weight;
    double total_score = h4_score + m30_score;
    
    if(total_score > 0.5) condition.overall_trend = TREND_BULLISH;
    else if(total_score < -0.5) condition.overall_trend = TREND_BEARISH;
    else condition.overall_trend = TREND_NEUTRAL;
    
    // 信頼度スコア（両方向一致度合い）
    if(condition.h4_trend == condition.m30_trend && condition.h4_trend != TREND_NEUTRAL) {
        condition.confidence_score = 0.9; // 高信頼度
    } else if(condition.h4_trend != TREND_NEUTRAL || condition.m30_trend != TREND_NEUTRAL) {
        condition.confidence_score = 0.6; // 中信頼度
    } else {
        condition.confidence_score = 0.3; // 低信頼度
    }
}

//+------------------------------------------------------------------+
//| 市場危険度スコア計算                                             |
//+------------------------------------------------------------------+
double CalculateMarketDangerScore(const MarketCondition &condition, ENUM_POSITION_TYPE position_type) {
    double danger_score = 0.0;
    
    // ポジション方向と市場トレンドの関係
    if(position_type == POSITION_TYPE_BUY) {
        if(condition.overall_trend == TREND_BEARISH) danger_score += 0.4;
        if(condition.h4_trend == TREND_BEARISH) danger_score += 0.3;
        if(condition.m30_trend == TREND_BEARISH) danger_score += 0.2;
    } else {
        if(condition.overall_trend == TREND_BULLISH) danger_score += 0.4;
        if(condition.h4_trend == TREND_BULLISH) danger_score += 0.3;
        if(condition.m30_trend == TREND_BULLISH) danger_score += 0.2;
    }
    
    // ボラティリティ補正
    if(condition.is_high_volatility) danger_score += 0.2;
    
    // 信頼度による補正
    danger_score *= condition.confidence_score;
    
    return danger_score;
}

//+------------------------------------------------------------------+
//| 統計的SL強化判定                                                 |
//+------------------------------------------------------------------+
SL_ACTION EvaluateSLStrengthening(ulong position_ticket, ENUM_POSITION_TYPE position_type) {
    MarketCondition condition;
    AnalyzeMarketCondition(condition);
    
    // 市場危険度計算
    double danger_score = CalculateMarketDangerScore(condition, position_type);
    
    // ポジション収益状況確認
    if(!PositionSelectByTicket(position_ticket)) return SL_MAINTAIN;
    double current_profit = PositionGetDouble(POSITION_PROFIT);
    bool is_profitable = current_profit > 0;
    
    // 段階的判定ロジック
    
    // 1. 極度危険：即座損切り
    if(danger_score >= extreme_danger_threshold && 
       condition.confidence_score > 0.8 && 
       current_profit < -100) { // 100以上の含み損
        return SL_IMMEDIATE_CUT;
    }
    
    // 2. 高危険：トレーリング撤退
    if(danger_score >= high_danger_threshold && condition.confidence_score > 0.6) {
        return SL_TRAIL_TIGHT;
    }
    
    // 3. 中程度危険：防御的SLTP
    if(danger_score > 0.3) {
        return SL_NEW_DEFENSIVE;
    }
    
    // 4. 有利状況：積極的運用
    if(danger_score < -favorable_threshold && is_profitable) {
        return SL_NEW_AGGRESSIVE;
    }
    
    // 5. 非常に有利：利益トレーリング
    if(danger_score < -favorable_threshold && 
       current_profit > trail_start_profit && 
       condition.confidence_score > 0.7) {
        return SL_TRAIL_PROFIT;
    }
    
    return SL_MAINTAIN;
}

//+------------------------------------------------------------------+
//| 即座決済実行                                                     |
//+------------------------------------------------------------------+
void ExecuteImmediateExit(ulong ticket) {
    MqlTradeRequest request = {};
    MqlTradeResult result = {};
    
    if(!PositionSelectByTicket(ticket)) return;
    
    double volume = PositionGetDouble(POSITION_VOLUME);
    ENUM_POSITION_TYPE pos_type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
    
    request.action = TRADE_ACTION_DEAL;
    request.position = ticket;
    request.symbol = _Symbol;
    request.volume = volume;
    request.type = (pos_type == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
    request.price = (pos_type == POSITION_TYPE_BUY) ? 
                   SymbolInfoDouble(_Symbol, SYMBOL_BID) : 
                   SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    request.deviation = 10;
    
    if(!OrderSend(request, result)) {
        Print("即座決済エラー: ", result.retcode, ", チケット: ", ticket);
    }
}

//+------------------------------------------------------------------+
//| 防御的SLTP設定                                                   |
//+------------------------------------------------------------------+
void SetDefensiveSLTP(ulong ticket, ENUM_POSITION_TYPE pos_type, double current_price) {
    double new_sl, new_tp;
    double open_price = PositionGetDouble(POSITION_PRICE_OPEN);
    
    if(pos_type == POSITION_TYPE_BUY) {
        new_sl = current_price - (200 * _Point);
        new_tp = open_price + (100 * _Point);
    } else {
        new_sl = current_price + (200 * _Point);
        new_tp = open_price - (100 * _Point);
    }
    
    ModifyPosition(ticket, new_sl, new_tp);
}

//+------------------------------------------------------------------+
//| 積極的SLTP設定                                                   |
//+------------------------------------------------------------------+
void SetAggressiveSLTP(ulong ticket, ENUM_POSITION_TYPE pos_type, double current_price) {
    double new_sl, new_tp;
    double open_price = PositionGetDouble(POSITION_PRICE_OPEN);
    
    if(pos_type == POSITION_TYPE_BUY) {
        new_sl = open_price - (100 * _Point);
        new_tp = current_price + (500 * _Point);
    } else {
        new_sl = open_price + (100 * _Point);
        new_tp = current_price - (500 * _Point);
    }
    
    ModifyPosition(ticket, new_sl, new_tp);
}

//+------------------------------------------------------------------+
//| トレーリングストップ設定                                         |
//+------------------------------------------------------------------+
void SetTrailingStop(ulong ticket, double trail_points, bool is_tight) {
    if(!PositionSelectByTicket(ticket)) return;
    
    ENUM_POSITION_TYPE pos_type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
    double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double current_sl = PositionGetDouble(POSITION_SL);
    
    double new_sl = current_sl;
    
    if(pos_type == POSITION_TYPE_BUY) {
        double potential_sl = current_price - trail_points * _Point;
        if(potential_sl > current_sl || current_sl == 0) {
            new_sl = potential_sl;
        }
    } else {
        double potential_sl = current_price + trail_points * _Point;
        if(potential_sl < current_sl || current_sl == 0) {
            new_sl = potential_sl;
        }
    }
    
    if(new_sl != current_sl) {
        ModifyPosition(ticket, new_sl, PositionGetDouble(POSITION_TP));
    }
}

//+------------------------------------------------------------------+
//| ポジション修正実行                                               |
//+------------------------------------------------------------------+
void ModifyPosition(ulong ticket, double new_sl, double new_tp) {
    MqlTradeRequest request = {};
    MqlTradeResult result = {};
    
    request.action = TRADE_ACTION_SLTP;
    request.position = ticket;
    request.sl = new_sl;
    request.tp = new_tp;
    
    if(!OrderSend(request, result)) {
        Print("ポジション修正エラー: ", result.retcode, ", チケット: ", ticket);
    } else {
        Print("ポジション修正成功: チケット ", ticket, ", 新SL: ", new_sl, ", 新TP: ", new_tp);
    }
}

//+------------------------------------------------------------------+
//| SL/TP調整実行                                                   |
//+------------------------------------------------------------------+
void ApplySLAdjustment(ulong ticket, SL_ACTION action, double current_sl, double current_tp) {
    if(action == SL_MAINTAIN) return;
    
    if(!PositionSelectByTicket(ticket)) return;
    
    double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    ENUM_POSITION_TYPE pos_type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
    double current_profit = PositionGetDouble(POSITION_PROFIT);
    
    switch(action) {
        case SL_IMMEDIATE_CUT:
            ExecuteImmediateExit(ticket);
            Print("即座損切り実行: チケット ", ticket, ", 損益: ", NormalizeDouble(current_profit, 2));
            break;
            
        case SL_TRAIL_TIGHT:
            SetTrailingStop(ticket, trail_step_points * 0.5, true);
            Print("タイトトレーリング開始: チケット ", ticket);
            break;
            
        case SL_NEW_DEFENSIVE:
            SetDefensiveSLTP(ticket, pos_type, current_price);
            Print("防御的SLTP設定: チケット ", ticket);
            break;
            
        case SL_NEW_AGGRESSIVE:
            SetAggressiveSLTP(ticket, pos_type, current_price);
            Print("積極的SLTP設定: チケット ", ticket);
            break;
            
        case SL_TRAIL_PROFIT:
            SetTrailingStop(ticket, trail_step_points, false);
            Print("利益トレーリング開始: チケット ", ticket, ", 利益: ", NormalizeDouble(current_profit, 2));
            break;
    }
}

//+------------------------------------------------------------------+
//| 統計データ更新                                                   |
//+------------------------------------------------------------------+
void UpdateStatistics(ulong ticket, SL_ACTION action, double profit) {
    MarketCondition condition;
    AnalyzeMarketCondition(condition);
    
    int pattern_id = 0;
    if(condition.h4_trend == TREND_BULLISH) pattern_id |= 1;
    if(condition.h4_trend == TREND_BEARISH) pattern_id |= 2;
    if(condition.m30_trend == TREND_BULLISH) pattern_id |= 4;
    if(condition.m30_trend == TREND_BEARISH) pattern_id |= 8;
    
    g_statistics[pattern_id].total_cases++;
    if(profit > 0) {
        g_statistics[pattern_id].successful_cases++;
    }
    g_statistics[pattern_id].total_return += profit;
    g_statistics[pattern_id].win_rate = (double)g_statistics[pattern_id].successful_cases / g_statistics[pattern_id].total_cases;
    g_statistics[pattern_id].expected_return = g_statistics[pattern_id].total_return / g_statistics[pattern_id].total_cases;
    g_statistics[pattern_id].last_update = TimeCurrent();
    
    Print("統計更新: パターン", pattern_id, 
          ", 総数:", g_statistics[pattern_id].total_cases,
          ", 勝率:", NormalizeDouble(g_statistics[pattern_id].win_rate * 100, 1), "%");
}

//+------------------------------------------------------------------+
//| 長時間保有ポジションをチェックして統計的SL調整適用              |
//+------------------------------------------------------------------+
void CheckLongPositionsWithStatisticalSL() {
    for(int i = PositionsTotal() - 1; i >= 0; i--) {
        ulong ticket = PositionGetTicket(i);
        if(ticket <= 0) continue;
        
        if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
        if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
        
        // ポジション保有時間チェック
        datetime open_time = (datetime)PositionGetInteger(POSITION_TIME);
        double hours_open = (TimeCurrent() - open_time) / 3600.0;
        
        if(hours_open > max_position_hours) {
            // タイムブレーカー発動対象 → 統計的SL調整判定
            ENUM_POSITION_TYPE pos_type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
            double current_sl = PositionGetDouble(POSITION_SL);
            double current_tp = PositionGetDouble(POSITION_TP);
            double current_profit = PositionGetDouble(POSITION_PROFIT);
            
            // 市場状況に基づくSL調整判定
            SL_ACTION action = EvaluateSLStrengthening(ticket, pos_type);
            
            // 判定結果に基づく処理実行
            ApplySLAdjustment(ticket, action, current_sl, current_tp);
            
            // タイムブレーカーロジック（新規注文停止）
            if(breaker_trigger_ticket != ticket) {
                order_suspension_until = TimeCurrent() + new_order_suspension_days * 24 * 3600;
                breaker_trigger_ticket = ticket;
                
                Print("タイムブレーカー発動");
                Print("長時間ポジション検出: チケット ", ticket);
                Print("保有時間: ", NormalizeDouble(hours_open, 1), " 時間");
                Print("新規注文停止期間: ", new_order_suspension_days, " 日間");
                Print("解除予定時刻: ", TimeToString(order_suspension_until));
                
                order_all_delete();
            }
            
            Print("長時間ポジション対応: チケット ", ticket, 
                  ", 保有時間: ", NormalizeDouble(hours_open, 1), "時間",
                  ", 損益: ", NormalizeDouble(current_profit, 2),
                  ", 判定: ", EnumToString(action));
                  
            // 統計データ更新
            UpdateStatistics(ticket, action, current_profit);
            
            return; // 一つでも長時間ポジションを見つけたら処理終了
        }
    }
    
    // ブレーカー解除チェック
    if(order_suspension_until > TimeCurrent() && breaker_trigger_ticket > 0) {
        bool trigger_position_exists = false;
        
        for(int i = PositionsTotal() - 1; i >= 0; i--) {
            ulong ticket = PositionGetTicket(i);
            if(ticket == breaker_trigger_ticket) {
                if(PositionGetString(POSITION_SYMBOL) == _Symbol && 
                   PositionGetInteger(POSITION_MAGIC) == MagicNumber) {
                    trigger_position_exists = true;
                    break;
                }
            }
        }
        
        if(!trigger_position_exists) {
            datetime original_suspension = order_suspension_until;
            order_suspension_until = 0;
            breaker_trigger_ticket = 0;
            
            Print("タイムブレーカー解除");
            Print("原因ポジションが決済されたため、早期にブレーカーを解除しました");
            Print("新規注文を再開します");
        }
    }
}

//+------------------------------------------------------------------+
//| ブレーカー状態を確認する関数                                     |
//+------------------------------------------------------------------+
void CheckBreakerStatus() {
    static datetime last_status_log = 0;
    
    if(TimeCurrent() - last_status_log > 600) {
        if(order_suspension_until > TimeCurrent()) {
            double remaining_hours = (order_suspension_until - TimeCurrent()) / 3600.0;
            Print("【ブレーカー状態】停止中: 残り ", NormalizeDouble(remaining_hours, 1), " 時間");
        }
        
        last_status_log = TimeCurrent();
    }
}

//+------------------------------------------------------------------+
//| ティック関数                                                      |
//+------------------------------------------------------------------+
void OnTick()
{
   // 1. グリッド更新チェック
   datetime current_bar_time = iTime(_Symbol, input_timeframe, 0);
   if(current_bar_time > last_grid_update)
   {
      Print("新しいバーが始まりました。グリッドを更新します。時間: ", TimeToString(current_bar_time));
      
      order_all_delete();
      
      if(GetHighLowPrices())
      {
         CalculateGridPrices();
      }
      
      // インジケーターキャッシュを無効化
      g_indicator_cache.ma_valid = false;
      g_indicator_cache.rsi_valid = false;
      
      last_grid_update = current_bar_time;
   }
   
   // 2. 統計的タイムブレーカー処理
   if(use_time_breaker)
   {
      CheckLongPositionsWithStatisticalSL();
      CheckBreakerStatus();
   }

   if(TimeCurrent() < order_suspension_until)
   {
      return; // 新規注文停止中
   }

   // 3. グリッド注文処理
   static datetime prev_tick_time = 0;
   datetime current_tick_time = TimeCurrent();
   
   if(current_tick_time - prev_tick_time >= 0.01)
   {
      prev_tick_time = current_tick_time;
      
      double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      
      for(int i = 0; i < input_honsuu; i++)
      {
         bool A = MathAbs(current_price - price_array[i]) >= 100 * _Point;
         bool B = checkPosition(price_array[i]);
         bool C = checkOrder(price_array[i]);
         
         if(A && B && C)
         {
            ma_reversal_order(price_array[i]);
         }
      }
   }
}

//+------------------------------------------------------------------+
//| 移動平均線またはRSIに基づいたリバーサル注文                     |
//+------------------------------------------------------------------+
void ma_reversal_order(double price)
{
   double current_price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   bool long_bias = false;  // ロングバイアスフラグ
   
   if(direction_method == METHOD_MA)
   {
      // 移動平均線ベースの判定（従来のロジック）
      double ma_value = getMAValue(0);
      long_bias = (current_price < ma_value);
   }
   else if(direction_method == METHOD_RSI)
   {
      // RSIベースの判定（逆張りロジック）
      double rsi_value = getRSIValue(0);
      
      if(rsi_value <= rsi_oversold)
      {
         long_bias = true;   // RSI売られすぎ → ロングバイアス
      }
      else if(rsi_value >= rsi_overbought)
      {
         long_bias = false;  // RSI買われすぎ → ショートバイアス
      }
      else
      {
         // RSI中立範囲では注文を出さない
         return;
      }
   }

   // バイアスに基づく注文実行
   if(long_bias)
   {
      // ロングバイアス：買い注文
      if(current_price < price)
      {
         position_entry_with_sltp(ORDER_TYPE_BUY_STOP, price);
      }
      else
      {
         position_entry_with_sltp(ORDER_TYPE_BUY_LIMIT, price);
      }
   }
   else
   {
      // ショートバイアス：売り注文
      if(current_price > price)
      {
         position_entry_with_sltp(ORDER_TYPE_SELL_STOP, price);
      }
      else
      {
         position_entry_with_sltp(ORDER_TYPE_SELL_LIMIT, price);
      }
   }
}

//+------------------------------------------------------------------+
//| 既存のポジションをチェックする関数                               |
//+------------------------------------------------------------------+
bool checkPosition(double price)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0)
        {
         if(PositionGetString(POSITION_SYMBOL) == _Symbol)
           {
            if(PositionGetInteger(POSITION_MAGIC) == MagicNumber)
              {
               if(MathAbs(PositionGetDouble(POSITION_PRICE_OPEN) - price) <= priceThreshold * _Point)
                 {
                  return false;
                 }
              }
           }
        }
     }

   return true;
  }

//+------------------------------------------------------------------+
//| 既存の注文をチェックする関数                                     |
//+------------------------------------------------------------------+
bool checkOrder(double price)
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong ticket = OrderGetTicket(i);
      if(ticket > 0)
        {
         if(OrderGetString(ORDER_SYMBOL) == _Symbol)
           {
            if(OrderGetInteger(ORDER_MAGIC) == MagicNumber)
              {
               if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN) - price) <= priceThreshold * _Point)
                 {
                  return false;
                 }
              }
           }
        }
     }
   return true;
  }

//+------------------------------------------------------------------+
//| ストップロスとテイクプロフィット付きの注文を出す関数            |
//+------------------------------------------------------------------+
void position_entry_with_sltp(ENUM_ORDER_TYPE order_type, double price)
  {
   MqlTradeRequest req = {};
   MqlTradeResult res = {};

   double entryPrice = 0;
   if(order_type == ORDER_TYPE_BUY_LIMIT || order_type == ORDER_TYPE_BUY_STOP)
     {
      entryPrice = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      req.tp = price + takeprofit * _Point;
      
      if(use_stoploss)
        {
         req.sl = price - stoploss * _Point;
        }
     }
   else if(order_type == ORDER_TYPE_SELL_LIMIT || order_type == ORDER_TYPE_SELL_STOP)
     {
      entryPrice = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      req.tp = price - takeprofit * _Point;
      
      if(use_stoploss)
        {
         req.sl = price + stoploss * _Point;
        }
     }

   req.action = TRADE_ACTION_PENDING;
   req.symbol = _Symbol;
   req.volume = lots;
   req.price = price;
   req.type = order_type;
   req.deviation = slippage;
   req.magic = MagicNumber;
   req.comment = "";
   req.type_filling = input_filling_mode;

   bool order_result = OrderSend(req, res);

   if(order_result == false)
     {
      Print("注文送信エラー: ", res.retcode);
     }
  }

//+------------------------------------------------------------------+
//| 単一の注文を削除する関数                                         |
//+------------------------------------------------------------------+
void order_delete(ulong ticket)
  {
   MqlTradeRequest req = {};
   MqlTradeResult res = {};
   req.action    = TRADE_ACTION_REMOVE;
   req.magic     = MagicNumber;
   req.order     = ticket;
   bool order_result = OrderSend(req, res);

   if(order_result == false)
     {
      Print("注文削除エラー: ", res.retcode);
     }
  }

//+------------------------------------------------------------------+
//| 全ての注文を削除する関数                                         |
//+------------------------------------------------------------------+
void order_all_delete()
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong ticket = OrderGetTicket(i);
      if(ticket > 0)
        {
         if(OrderGetString(ORDER_SYMBOL) == _Symbol)
           {
            if(OrderGetInteger(ORDER_MAGIC) == MagicNumber)
              {
               order_delete(ticket);
              }
           }
        }
     }
  }
//+------------------------------------------------------------------+

