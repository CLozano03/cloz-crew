# Sourced first by a test that files state: drops the CLOZ_* a worker's shell exports, so only the test's own temp dirs are used.
# CLOZ_TEST_* (run.sh's own settings) stay.
for v in ${!CLOZ_@}; do [[ $v == CLOZ_TEST_* ]] || unset "$v"; done
