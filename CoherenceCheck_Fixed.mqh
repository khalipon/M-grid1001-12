//+------------------------------------------------------------------+
//|                     CoherenceCheck_Fixed.mqh                    |
//|              整合性チェック（関数重複回避版）                    |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| 整合性チェック設定                                               |
//+------------------------------------------------------------------+
input group "========== 整合性チェック：リスク基準 =========="
input double InpCoherenceMaxDD = 30.0;              // 整合性：最大DD許容値（%・超えたら減点）
input double InpCoherenceMinProfitFactor = 1.1;     // 整合性：最小PF（これ以下は減点）
input int InpCoherenceMinTrades = 20;               // 整合性：最小取引数（これ以下は減点）

input group "========== 整合性チェック：過最適化検出 =========="
input double InpCoherenceMaxSharpe = 8.0;           // 整合性：最大SR（過最適化検出・超えたら減点）
input double InpCoherenceMinWinRate = 0.3;          // 整合性：最小勝率（30%以下は減点）
input double InpCoherenceMaxWinRate = 0.85;         // 整合性：最大勝率（85%超は怪しいので減点）

//+------------------------------------------------------------------+
//| 取引データ収集（Coherence専用・重複回避）                        |
//+------------------------------------------------------------------+
void Coherence_CollectTradeProfits(double &profits[])
{
   ArrayResize(profits, 0);
   
   uint totalDeals = HistoryDealsTotal();
   
   for(uint i = 0; i < totalDeals; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      
      if(HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_OUT)
      {
         double profit = HistoryDealGetDouble(ticket, DEAL_PROFIT);
         double swap = HistoryDealGetDouble(ticket, DEAL_SWAP);
         double commission = HistoryDealGetDouble(ticket, DEAL_COMMISSION);
         
         double totalPnL = profit + swap + commission;
         
         if(MathIsValidNumber(totalPnL))
         {
            int oldSize = ArraySize(profits);
            ArrayResize(profits, oldSize + 1);
            profits[oldSize] = totalPnL;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| 整合性チェック：基本指標検証                                     |
//+------------------------------------------------------------------+
double CalculateCoherencePenalty()
{
   HistorySelect(0, TimeCurrent());
   
   double penalty = 1.0;
   
   // 1. 取引数チェック
   double trades = TesterStatistics(STAT_TRADES);
   if(trades < InpCoherenceMinTrades)
   {
      penalty *= 0.5;
   }
   
   // 2. DDチェック
   double equityDD = TesterStatistics(STAT_EQUITYDD_PERCENT);
   if(equityDD > InpCoherenceMaxDD)
   {
      penalty *= 0.3;
   }
   else if(equityDD > InpCoherenceMaxDD * 0.8)
   {
      penalty *= 0.7;
   }
   
   // 3. プロフィットファクターチェック
   double grossProfit = TesterStatistics(STAT_GROSS_PROFIT);
   double grossLoss = TesterStatistics(STAT_GROSS_LOSS);
   double pf = (grossLoss != 0) ? grossProfit / MathAbs(grossLoss) : 0;
   
   if(pf < InpCoherenceMinProfitFactor)
   {
      penalty *= 0.4;
   }
   
   // 4. シャープレシオ異常値チェック（過最適化検出）
   double sharpe = TesterStatistics(STAT_SHARPE_RATIO);
   if(sharpe > InpCoherenceMaxSharpe)
   {
      // 異常に高いSRは疑わしい
      penalty *= 0.6;
   }
   
   // 5. 勝率チェック
   double winTrades = TesterStatistics(STAT_PROFIT_TRADES);
   double winRate = (trades > 0) ? winTrades / trades : 0;
   
   if(winRate < InpCoherenceMinWinRate)
   {
      penalty *= 0.5;
   }
   else if(winRate > InpCoherenceMaxWinRate)
   {
      // 異常に高い勝率も疑わしい
      penalty *= 0.7;
   }
   
   // 6. 利益の分布チェック
   double profits[];
   Coherence_CollectTradeProfits(profits);
   int size = ArraySize(profits);
   
   if(size >= 20)
   {
      // 極端な外れ値チェック
      double sortedProfits[];
      ArrayResize(sortedProfits, size);
      for(int i = 0; i < size; i++) sortedProfits[i] = profits[i];
      ArraySort(sortedProfits);
      
      // 上位10%の利益集中度
      int top10Count = MathMax(1, (int)(size * 0.1));
      double top10Sum = 0;
      double totalSum = 0;
      
      for(int i = size - top10Count; i < size; i++)
         top10Sum += sortedProfits[i];
      
      for(int i = 0; i < size; i++)
         totalSum += sortedProfits[i];
      
      if(totalSum > 0)
      {
         double concentration = top10Sum / totalSum;
         if(concentration > 0.7)
         {
            // 利益が上位に集中しすぎ（不安定）
            penalty *= 0.8;
         }
      }
   }
   
   // 7. バランスDD vs エクイティDD乖離チェック
   double balanceDD = TesterStatistics(STAT_BALANCEDD_PERCENT);
   double ddGap = MathAbs(equityDD - balanceDD);
   
   if(ddGap > 10.0)
   {
      // 含み損が大きすぎる可能性
      penalty *= 0.85;
   }
   
   return MathMax(0.1, penalty);
}

//+------------------------------------------------------------------+
//| CoherenceCheckOnTester関数                                      |
//+------------------------------------------------------------------+
double CoherenceCheckOnTester()
{
   double trades = TesterStatistics(STAT_TRADES);
   if(trades < InpCoherenceMinTrades) return 0;
   
   double profit = TesterStatistics(STAT_PROFIT);
   if(profit <= 0) return 0;
   
   double coherencePenalty = CalculateCoherencePenalty();
   
   // DDベースの基本スコア
   double equityDD = TesterStatistics(STAT_EQUITY_DD_RELATIVE);
   if(equityDD < 0.1) return 0;
   
   double dd_score;
   if(equityDD < 2.0)       dd_score = 100000.0;
   else if(equityDD < 3.0)  dd_score = 50000.0;
   else if(equityDD < 5.0)  dd_score = 10000.0;
   else if(equityDD < 8.0)  dd_score = 2000.0;
   else if(equityDD < 12.0) dd_score = 1000.0;
   else if(equityDD < 15.0) dd_score = 500.0;
   else                     dd_score = 100.0;
   
   // 整合性ペナルティ適用
   return dd_score * coherencePenalty * MathSqrt(profit / 1000.0);
}
//+------------------------------------------------------------------+
/*
=== 整合性チェック機能 ===

このモジュールは「見かけ倒しパラメータ」を排除します：

1. 異常値検出
   - 異常に高いシャープレシオ（過最適化）
   - 異常に高い勝率（カーブフィッティング）
   
2. 利益の健全性
   - 利益の集中度チェック
   - 極端な外れ値依存の検出
   
3. リスク指標の整合性
   - DD相関チェック
   - バランスvsエクイティ乖離
   
4. 基本品質保証
   - 最小取引数
   - 最小プロフィットファクター
   - 最大DD制限

使用推奨：
- コアパラメータ絞り込み時
- 「見た目は良いが実は脆弱」を排除したい時
- ロバストテストの前段階フィルターとして
*/

