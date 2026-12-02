# liquid-ron e4b0b7c256 — clone/commit/hash/build/test evidence

## git
e4b0b7c256bb2fe73b4a9c945415c3dcc935b61d

## scope.txt
./src/ValidatorTracker.sol
./src/RonHelper.sol
./src/Pausable.sol
./src/LiquidRon.sol
./src/LiquidProxy.sol
./src/Escrow.sol
## sha256 (src/)
9b30326326989ee8a92a8ca7cc96b1fd92fe68350671e2ad8f6654a60c0ec701  src/Escrow.sol
6f071b0eae6a583f7ff085921af2448dcf6bda9b07faa0d7c0cf5b9a35998c86  src/LiquidProxy.sol
b0c54d4c8b593bc1c197f7644b9acef822570dd7e951a3bd0621a28e41c2882a  src/LiquidRon.sol
31b95a337c543007ca59a01f2248f2bf1df8c7a3b01a5bd2b89cf608d4f05cd0  src/Pausable.sol
18435ceb01e74a272fdce8702daf162b3ab087ad5c38c0739ead85bc8cdc1c58  src/RonHelper.sol
15ddbdb5dfdc142f432de225e7a9c8d1826e862c09ffed69d202157df211a921  src/ValidatorTracker.sol

## build+test (offline container)
docker run --rm --network none --memory 2g --cpus 1 --pids-limit 512 -v $PWD:/work -v /tmp/svm-020:/root/.svm -w /work audit-foundry:1.10.1 FOUNDRY_OFFLINE=true forge test --use 0.8.26
=> 41 tests passed, 0 failed, 0 skipped (3 suites)
