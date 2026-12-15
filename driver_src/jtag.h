#ifndef _JTAG_H
#define _JTAG_H
#ifndef _JTAG_H_
#define _JTAG_H_

#include <cstdint>
#include <span>

#include "periphslv.h"


class Jtag final : private PeriphSlv {
public:
    enum class Regs : uintptr_t {
        kCtrl= 0x000,
        kStat = 0x004,
        kCmd = 0x008,
        kData = 0x100
    };

    enum CtrlReg {
        JtagReset = 1 << 0,
        JtagEnable = 1 << 1,
        ScalerShift = 2,
        ScalerMask = 0x7f << ScalerShift
    };

    enum StatReg {
        TdoValid     = 1 << 0,
        InstantTdo   = 1 << 1,
        Done         = 1 << 2,
        Transmitting = 1 << 3,
        TxReady      = 1 << 4,
        CmdReady     = 1 << 5
    };

    enum CmdType {
        TDI = 0,
        TMS = 1,
        TMS_TDI = 2,
        CLOCK = 3,
        SET_TDI_TMS = 4
    };

    enum class Cmd{
        SET_TDI       = 1 << 0,
        SET_TMS       = 1 << 1,
        SIZE_SHIFT    = 2,
        SIZE_MASK     = 0x3FFF << SIZE_SHIFT,
        CMDTYPE_SHIFT = 16,
        CMDTYPE_MASK  = 0x7 << CMDTYPE_SHIFT,
        EN_TDO        = 1 << 19 
    };

    explicit constexpr Jtag(uintptr_t base)
        : PeriphSlv{base}
    {
    }

    void init(unsigned scaler);

    void setScaler(uint32_t scaler);
    void jtagEnable(bool en);
    void jtagReset();

    uint8_t getTdo() const {
        return readReg(Regs::kStat) & StatReg::InstantTdo;
    }

    bool isTransmitting() const {
        return readReg(Regs::kStat) & StatReg::Transmitting;
    }

    bool isTdoValid() const {
        return readReg(Regs::kStat) & StatReg::TdoValid;
    }

    bool isTxReady() const {
        return readReg(Regs::kStat) & StatReg::TxReady;
    }

    bool isCmdReady() const {
        return readReg(Regs::kStat) & StatReg::CmdReady;
    }


    void putTms(uint32_t size, std::span<uint32_t> data);
    std::span<uint32_t> putTmsGetTdo(uint32_t size, std::span<uint32_t> data);

    void putTdi(uint32_t size, std::span<uint32_t> data);
    std::span<uint32_t> putTdiGetTdo(uint32_t size, std::span<uint32_t> data);

    void putTdiTms(uint32_t size, std::span<uint32_t> data);
    std::span<uint32_t> putTdiTmsGetTdo(uint32_t size, std::span<uint32_t> data);

    void clockTck(uint32_t size, bool tdi, bool tms);

private:
    uint32_t buildCmd(bool enTdo, CmdType type, uint32_t size,
        bool setTdi, bool setTms);

    std::span<uint32_t> transfer(CmdType type, uint32_t size, std::span<uint32_t> data, bool read_tdo);

    std::array<uint32_t, 375> tdo;
};

#endif


#endif /* _JTAG_H */
