import { expect } from "chai";
import { ethers, network } from "hardhat";
import { anyValue } from "@nomicfoundation/hardhat-chai-matchers/withArgs";

async function moveTime(seconds: number) {
  await network.provider.send("evm_increaseTime", [seconds]);
  await network.provider.send("evm_mine");
}

describe("DAOGovernance - proposal lifecycle", function () {
  async function fixture() {
    const [admin, alice, bob, carol, recipient] = await ethers.getSigners();
    const Governance = await ethers.getContractFactory("DAOGovernance");
    const gov = await Governance.deploy(10, 600, 1_000_000_000, 2 * 24 * 3600, ethers.parseEther("2"));
    await gov.waitForDeployment();

    await gov.connect(admin).deposit({ value: ethers.parseEther("100") });
    await gov.connect(alice).deposit({ value: ethers.parseEther("100") });
    await gov.connect(bob).deposit({ value: ethers.parseEther("50") });
    await gov.connect(carol).deposit({ value: ethers.parseEther("20") });

    return { gov, admin, alice, bob, carol, recipient };
  }

  it("creates proposal with unique id and moves states correctly", async function () {
    const { gov, admin, alice, recipient } = await fixture();

    await expect(gov.connect(admin).propose(1, recipient.address, ethers.parseEther("10"), "exp bet"))
      .to.emit(gov, "ProposalCreated")
      .withArgs(1, admin.address, 1, ethers.parseEther("10"), recipient.address, "exp bet", anyValue, anyValue);

    expect(await gov.proposalCount()).to.equal(1);
    expect(await gov.getProposalState(1)).to.equal(0);

    await moveTime(15);
    expect(await gov.getProposalState(1)).to.equal(1);

    await gov.connect(admin).castVote(1, 1);
    await gov.connect(alice).castVote(1, 1);

    await moveTime(700);
    expect(await gov.getProposalState(1)).to.equal(3);

    await gov.queue(1);
    expect(await gov.getProposalState(1)).to.equal(4);
  });

  it("rejects proposal from account below minimum proposer power", async function () {
    const { gov, recipient } = await fixture();
    const [, , , , tiny] = await ethers.getSigners();
    await gov.connect(tiny).deposit({ value: ethers.parseEther("0.1") });

    await expect(
      gov.connect(tiny).propose(2, recipient.address, ethers.parseEther("0.5"), "small expense")
    ).to.be.reverted;
  });

  it("handles zero-vote and tie proposals as defeated", async function () {
    const { gov, admin, alice, recipient } = await fixture();

    await gov.connect(admin).propose(0, recipient.address, ethers.parseEther("8"), "zero vote");
    await moveTime(700);
    expect(await gov.getProposalState(1)).to.equal(2);

    await gov.connect(admin).propose(2, recipient.address, ethers.parseEther("1"), "tie vote");
    await moveTime(15);
    await gov.connect(admin).castVote(2, 1);
    await gov.connect(alice).castVote(2, 0);
    await moveTime(700);

    expect(await gov.getProposalState(2)).to.equal(2);
  });
});
