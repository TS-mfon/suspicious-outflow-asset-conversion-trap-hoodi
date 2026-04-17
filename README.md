# Suspicious Outflow + Asset Conversion Trap

Hoodi testnet Drosera trap for detecting rapid exchange-wallet outflows that are followed by ETH/TRX-adjacent conversion routes.

The trap samples normalized custody metrics from a monitored target and only triggers when multiple signals agree:

- recent outflow is large compared with the custody baseline;
- total exchange-controlled holdings drop abruptly across the sampling window;
- WETH route volume or TRX bridge/router volume increases in the same window;
- the activity is sudden instead of a gradual withdrawal pattern.

When the heuristic fires, `shouldRespond` returns calldata for `pauseWithdrawals()`, allowing a response contract to pause withdrawals or forward the circuit-breaker action to the monitored protocol.
