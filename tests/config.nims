## The tests' own settings, on top of the root config.nims.

# test_style reads and walks every source file at compile time; the code
# base outgrew the VM's default 10 M iterations.
switch("maxLoopIterationsVM", "1000000000")
