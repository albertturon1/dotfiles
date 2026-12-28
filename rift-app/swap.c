#include <errno.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s A B\n", argv[0]);
        return 2;
    }
    if (renamex_np(argv[1], argv[2], RENAME_SWAP) != 0) {
        fprintf(stderr, "rift-swap: cannot exchange '%s' and '%s': %s\n",
                argv[1], argv[2], strerror(errno));
        return 1;
    }
    return 0;
}
