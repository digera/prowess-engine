package shape

import "base:runtime"

@(private)
default_context :: proc "contextless" () -> runtime.Context {return runtime.default_context()}
