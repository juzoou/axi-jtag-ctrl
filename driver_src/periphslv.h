#ifndef _PERIPHSLV_H_
#define _PERIPHSLV_H_


#include <cstdint>

class PeriphSlv {
protected:
    constexpr PeriphSlv(uintptr_t base)
        : base_addr_{base}
    {
    }

    PeriphSlv(const PeriphSlv&) = delete;
    PeriphSlv(PeriphSlv&&) = default;

    PeriphSlv& operator=(const PeriphSlv&) = default;
    PeriphSlv& operator=(PeriphSlv&&) = delete;

    template<typename T = uint32_t>
    inline void writeReg(auto offset, T data) {
        *reinterpret_cast<volatile T*>(base_addr_ + static_cast<uintptr_t>(offset)) = data;
    }

    template<typename T = uint32_t>
    [[maybe_unused]] inline T readReg(auto offset) const {
        return *reinterpret_cast<volatile T*>(base_addr_ + static_cast<uintptr_t>(offset));
    }

public:
    uintptr_t base() const { return base_addr_; }

private:
    const uintptr_t base_addr_;
};

#endif // _PERIPHSLV_H_
